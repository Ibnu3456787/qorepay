// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// QoreChain precompiles (active on the qorechain-diana testnet, EVM chain 9800).
interface IQorePQC {
    /// ML-DSA-87 (FIPS 204) verification: 2592-byte key, 4627-byte signature.
    function pqcVerify(bytes calldata pubkey, bytes calldata signature, bytes calldata message)
        external view returns (bool valid);

    /// The ML-DSA-87 key an account registered on chain.
    function pqcKeyStatus(address account)
        external view returns (bool registered, uint8 algorithmId, bytes memory pubkey, bool possessionProven);
}

/// @title QorePay
/// @notice Quantum-safe AI-agent invoice payments on QoreChain (diana testnet).
/// A merchant issues an invoice; a linked AI agent pays it — and ONLY it —
/// under on-chain enforced limits (per-payment cap, per-category cap, daily
/// cap, expiry, revoke). Payment sits in escrow until the merchant confirms
/// delivery or auto-release passes; disputes go to a bonded judge, with an
/// appeal window and a final second ruling. High-value release / dispute
/// execution additionally requires a guardian ML-DSA-87 signature verified
/// on chain by the pqcVerify precompile (QDayVault pattern).
///
/// Money units: wei, where 1 QOR = 1e18 wei (EVM native currency).
contract QorePay {
    IQorePQC internal constant PQC_VERIFY = IQorePQC(0x0000000000000000000000000000000000000a01);
    IQorePQC internal constant PQC_KEYS = IQorePQC(0x0000000000000000000000000000000000000a02);

    uint256 public constant QOR = 1 ether;
    /// Above this amount, release / dispute execution needs a guardian PQ signature.
    uint256 public constant PQ_THRESHOLD = 5 * QOR;
    /// Appeal window after the first ruling (testnet demo parameter).
    uint256 public constant APPEAL_WINDOW = 1 hours;
    /// Auto-release delay after payment when nobody disputes.
    uint256 public constant AUTO_RELEASE_DELAY = 1 hours;
    /// Bond a judge must post to rule.
    uint256 public constant JUDGE_BOND = 0.5 ether;
    /// Bond an appellant must post to appeal a ruling.
    uint256 public constant APPEAL_BOND = 0.1 ether;

    address public immutable owner;
    /// The account whose registered ML-DSA-87 key guards high-value execution.
    address public immutable guardian;
    /// Replay protection for PQ-guarded executions.
    uint256 public pqNonce;

    enum Status {
        Pending, // created, awaiting payment
        Paid, // paid, funds in escrow
        Released, // escrow released to merchant
        Refunded, // escrow refunded to buyer
        Disputed, // in dispute
        Expired // never paid before expiry

    }

    struct Invoice {
        uint256 id;
        address merchant;
        address buyer;
        uint256 amount;
        uint256 expiry;
        uint256 paidAt;
        uint256 autoReleaseAt;
        bytes32 category;
        string memo;
        Status status;
        uint256 subscriptionId; // 0 = standalone
    }

    struct Merchant {
        string name;
        address payout;
        uint256 completedInvoices;
        uint256 disputesLost;
        bool registered;
    }

    struct AgentLink {
        uint256 perTxCap;
        uint256 dailyCap;
        uint256 spentToday;
        uint256 dayId;
        uint256 expiry;
        bool revoked;
    }

    struct Subscription {
        uint256 id;
        address merchant;
        address buyer;
        uint256 amount;
        uint256 periods;
        uint256 periodsPaid;
        uint256 intervalSeconds;
        uint256 nextDue;
        bytes32 category;
        string memo;
        bool active;
    }

    struct Dispute {
        address opener;
        string evidenceNote;
        address firstJudge;
        bool firstRulingRelease; // true = release to merchant, false = refund buyer
        uint256 rulingAt;
        bool appealed;
        address appellant;
        uint256 appealBond;
        address appealJudge;
        bool resolved;
    }

    uint256 public nextInvoiceId = 1;
    uint256 public nextSubscriptionId = 1;
    mapping(uint256 => Invoice) public invoices;
    mapping(address => Merchant) public merchants;
    mapping(address => uint256) public balances; // buyer deposited funds
    mapping(address => mapping(address => AgentLink)) public agentLinks; // buyer => agent => link
    mapping(address => mapping(address => mapping(bytes32 => uint256))) public categoryCaps; // buyer => agent => category => cap
    mapping(address => mapping(address => mapping(bytes32 => bool))) public hasCategoryCap;
    mapping(uint256 => Dispute) public disputes;
    mapping(address => bool) public judges;
    mapping(uint256 => uint256) public subscriptionInvoices; // subscriptionId => last invoice id (0 = none yet)
    mapping(address => uint256) public judgeBond;
    mapping(uint256 => Subscription) public subscriptions;

    event MerchantRegistered(address indexed merchant, string name);
    event InvoiceCreated(
        uint256 indexed id, address indexed merchant, address indexed buyer, uint256 amount, bytes32 category
    );
    event InvoicePaid(uint256 indexed id, address indexed agent, uint256 amount);
    event InvoicePayRefused(uint256 indexed id, address indexed agent, string reason);
    event InvoiceReleased(uint256 indexed id, address indexed merchant, uint256 amount);
    event InvoiceRefunded(uint256 indexed id, address indexed buyer, uint256 amount);
    event InvoiceExpired(uint256 indexed id);
    event DisputeOpened(uint256 indexed id, address indexed opener, string evidenceNote);
    event RulingMade(uint256 indexed id, address indexed judge, bool release);
    event AppealFiled(uint256 indexed id, address indexed appellant);
    event AppealRuled(uint256 indexed id, address indexed judge, bool release);
    event JudgeSlashed(address indexed judge, address indexed appellant, uint256 amount);
    event AgentLinked(address indexed buyer, address indexed agent, uint256 perTxCap, uint256 dailyCap, uint256 expiry);
    event AgentRevoked(address indexed buyer, address indexed agent);
    event FundsDeposited(address indexed buyer, uint256 amount);
    event FundsWithdrawn(address indexed buyer, uint256 amount);
    event JudgeRegistered(address indexed judge);
    event SubscriptionCreated(uint256 indexed id, address indexed merchant, address indexed buyer, uint256 periods);
    event PeriodInvoiceCreated(uint256 indexed subscriptionId, uint256 indexed invoiceId);

    error NotMerchant();
    error NotBuyer();
    error NotAgent();
    error NotJudge();
    error NotGuardian();
    error BadStatus();
    error ExpiredInvoice();
    error InsufficientBalance();
    error OverPerTxCap();
    error OverCategoryCap();
    error OverDailyCap();
    error AgentExpired();
    error AgentIsRevoked();
    error GuardianKeyNotRegistered();
    error GuardianKeyNotProven();
    error BadPqcSignature();
    error TransferFailed();
    error WrongBond();
    error AlreadyJudge();
    error NotParty();
    error NoAppealWindow();
    error AppealAlreadyFiled();
    error SameJudge();
    error NotDue();

    constructor(address guardian_) {
        owner = msg.sender;
        guardian = guardian_;
    }

    // ---- merchants ----

    function registerMerchant(string calldata name) external {
        merchants[msg.sender] =
            Merchant({name: name, payout: msg.sender, completedInvoices: 0, disputesLost: 0, registered: true});
        emit MerchantRegistered(msg.sender, name);
    }

    // ---- buyer funds ----

    function deposit() external payable {
        balances[msg.sender] += msg.value;
        emit FundsDeposited(msg.sender, msg.value);
    }

    function withdrawFunds(uint256 amount) external {
        if (balances[msg.sender] < amount) revert InsufficientBalance();
        balances[msg.sender] -= amount;
        (bool ok,) = msg.sender.call{value: amount}("");
        if (!ok) revert TransferFailed();
        emit FundsWithdrawn(msg.sender, amount);
    }

    // ---- agent session keys ----

    function linkAgent(
        address agent,
        uint256 perTxCap,
        uint256 dailyCap,
        uint256 expiry,
        bytes32[] calldata categories,
        uint256[] calldata caps
    ) external {
        require(categories.length == caps.length, "categories/caps length mismatch");
        require(perTxCap > 0 && dailyCap > 0, "caps must be > 0");
        AgentLink storage link = agentLinks[msg.sender][agent];
        link.perTxCap = perTxCap;
        link.dailyCap = dailyCap;
        link.spentToday = 0;
        link.dayId = block.timestamp / 1 days;
        link.expiry = expiry;
        link.revoked = false;
        for (uint256 i = 0; i < categories.length; i++) {
            categoryCaps[msg.sender][agent][categories[i]] = caps[i];
            hasCategoryCap[msg.sender][agent][categories[i]] = true;
        }
        emit AgentLinked(msg.sender, agent, perTxCap, dailyCap, expiry);
    }

    function revokeAgent(address agent) external {
        agentLinks[msg.sender][agent].revoked = true;
        emit AgentRevoked(msg.sender, agent);
    }

    // ---- invoices ----

    function createInvoice(address buyer, uint256 amount, uint256 expiry, bytes32 category, string calldata memo)
        external
        returns (uint256 id)
    {
        if (!merchants[msg.sender].registered) revert NotMerchant();
        if (expiry <= block.timestamp) revert ExpiredInvoice();
        id = nextInvoiceId++;
        invoices[id] = Invoice({
            id: id,
            merchant: msg.sender,
            buyer: buyer,
            amount: amount,
            expiry: expiry,
            paidAt: 0,
            autoReleaseAt: 0,
            category: category,
            memo: memo,
            status: Status.Pending,
            subscriptionId: 0
        });
        emit InvoiceCreated(id, msg.sender, buyer, amount, category);
    }

    function markExpired(uint256 invoiceId) external {
        Invoice storage inv = invoices[invoiceId];
        if (inv.status != Status.Pending) revert BadStatus();
        if (block.timestamp <= inv.expiry) revert NotDue();
        inv.status = Status.Expired;
        emit InvoiceExpired(invoiceId);
    }

    // ---- agent payment (invoice only) ----

    function _checkAgentCaps(address buyer, address agent, uint256 amount, bytes32 category)
        internal
        view
        returns (string memory reason)
    {
        AgentLink storage link = agentLinks[buyer][agent];
        if (link.perTxCap == 0 && link.dailyCap == 0) return "agent not linked";
        if (link.revoked) return "agent revoked";
        if (block.timestamp > link.expiry) return "agent link expired";
        if (amount > link.perTxCap) return "over per-tx cap";
        if (hasCategoryCap[buyer][agent][category] && amount > categoryCaps[buyer][agent][category]) {
            return "over category cap";
        }
        uint256 today = block.timestamp / 1 days;
        uint256 spent = link.dayId == today ? link.spentToday : 0;
        if (spent + amount > link.dailyCap) return "over daily cap";
        return "";
    }

    function _payInvoice(address payer, uint256 invoiceId) internal returns (bool ok, string memory reason) {
        Invoice storage inv = invoices[invoiceId];
        if (inv.id == 0) return (false, "invoice does not exist");
        if (inv.status != Status.Pending) return (false, "invoice not pending");
        if (block.timestamp > inv.expiry) return (false, "invoice expired");
        if (payer == inv.buyer) {
            // The buyer pays their own invoice directly: own money, no caps.
        } else {
            // The agent pays: full cap enforcement, invoice-only.
            reason = _checkAgentCaps(inv.buyer, payer, inv.amount, inv.category);
            if (bytes(reason).length > 0) return (false, reason);
            AgentLink storage link = agentLinks[inv.buyer][payer];
            uint256 today = block.timestamp / 1 days;
            if (link.dayId != today) {
                link.dayId = today;
                link.spentToday = 0;
            }
            link.spentToday += inv.amount;
        }
        if (balances[inv.buyer] < inv.amount) return (false, "buyer balance too low");

        balances[inv.buyer] -= inv.amount;
        inv.status = Status.Paid;
        inv.paidAt = block.timestamp;
        inv.autoReleaseAt = block.timestamp + AUTO_RELEASE_DELAY;
        emit InvoicePaid(invoiceId, payer, inv.amount);
        return (true, "");
    }

    /// The agent pays one invoice. Reverts with the reason on refusal.
    function agentPay(uint256 invoiceId) external {
        (bool ok, string memory reason) = _payInvoice(msg.sender, invoiceId);
        if (!ok) revert(reason);
    }

    /// The agent pays many invoices in one run. Refusals are reported per
    /// invoice via InvoicePayRefused and do not revert the whole batch.
    function agentPayBatch(uint256[] calldata invoiceIds) external returns (uint256 paid) {
        for (uint256 i = 0; i < invoiceIds.length; i++) {
            (bool ok, string memory reason) = _payInvoice(msg.sender, invoiceIds[i]);
            if (ok) paid++;
            else emit InvoicePayRefused(invoiceIds[i], msg.sender, reason);
        }
    }

    // ---- escrow release / refund ----

    function _pqMessage(uint256 invoiceId, bytes32 action, uint256 amount, uint256 nonce_)
        public
        view
        returns (bytes memory)
    {
        return abi.encodePacked("QorePay:pq:v1", block.chainid, address(this), invoiceId, action, amount, nonce_);
    }

    /// High-value execution needs a guardian ML-DSA-87 signature. Low-value
    /// execution passes with an empty signature.
    function _requirePqGuard(uint256 invoiceId, bytes32 action, uint256 amount, bytes calldata mldsaSignature)
        internal
    {
        if (amount <= PQ_THRESHOLD) return;
        (bool registered,, bytes memory pubkey, bool proven) = PQC_KEYS.pqcKeyStatus(guardian);
        if (!registered || pubkey.length == 0) revert GuardianKeyNotRegistered();
        if (!proven) revert GuardianKeyNotProven();
        uint256 n = pqNonce;
        if (!PQC_VERIFY.pqcVerify(pubkey, mldsaSignature, _pqMessage(invoiceId, action, amount, n))) {
            revert BadPqcSignature();
        }
        pqNonce = n + 1;
    }

    function _release(Invoice storage inv) internal {
        inv.status = Status.Released;
        merchants[inv.merchant].completedInvoices += 1;
        (bool ok,) = payable(inv.merchant).call{value: inv.amount}("");
        if (!ok) revert TransferFailed();
        emit InvoiceReleased(inv.id, inv.merchant, inv.amount);
    }

    function _refund(Invoice storage inv) internal {
        inv.status = Status.Refunded;
        merchants[inv.merchant].disputesLost += 1;
        balances[inv.buyer] += inv.amount;
        emit InvoiceRefunded(inv.id, inv.buyer, inv.amount);
    }

    /// Merchant confirms delivery; escrow releases. High value => PQ signature.
    function confirmDelivery(uint256 invoiceId, bytes calldata mldsaSignature) external {
        Invoice storage inv = invoices[invoiceId];
        if (inv.merchant != msg.sender) revert NotMerchant();
        if (inv.status != Status.Paid) revert BadStatus();
        _requirePqGuard(invoiceId, "release", inv.amount, mldsaSignature);
        _release(inv);
    }

    /// Anyone may trigger auto-release once the delay passed with no dispute.
    function claimRelease(uint256 invoiceId, bytes calldata mldsaSignature) external {
        Invoice storage inv = invoices[invoiceId];
        if (inv.status != Status.Paid) revert BadStatus();
        if (block.timestamp < inv.autoReleaseAt) revert NotDue();
        _requirePqGuard(invoiceId, "release", inv.amount, mldsaSignature);
        _release(inv);
    }

    // ---- disputes: bonded judge, appeal, final second ruling ----

    function registerJudge() external payable {
        if (judges[msg.sender]) revert AlreadyJudge();
        if (msg.value != JUDGE_BOND) revert WrongBond();
        judges[msg.sender] = true;
        judgeBond[msg.sender] = msg.value;
        emit JudgeRegistered(msg.sender);
    }

    function openDispute(uint256 invoiceId, string calldata evidenceNote) external {
        Invoice storage inv = invoices[invoiceId];
        if (msg.sender != inv.buyer && msg.sender != inv.merchant) revert NotParty();
        if (inv.status != Status.Paid) revert BadStatus();
        inv.status = Status.Disputed;
        disputes[invoiceId] = Dispute({
            opener: msg.sender,
            evidenceNote: evidenceNote,
            firstJudge: address(0),
            firstRulingRelease: false,
            rulingAt: 0,
            appealed: false,
            appellant: address(0),
            appealBond: 0,
            appealJudge: address(0),
            resolved: false
        });
        emit DisputeOpened(invoiceId, msg.sender, evidenceNote);
    }

    /// First ruling by a bonded judge who is not a party. Execution waits for
    /// the appeal window; call finalizeRuling after it passes.
    function rule(uint256 invoiceId, bool release) external {
        Invoice storage inv = invoices[invoiceId];
        if (!judges[msg.sender]) revert NotJudge();
        if (inv.status != Status.Disputed) revert BadStatus();
        if (msg.sender == inv.buyer || msg.sender == inv.merchant) revert NotParty();
        Dispute storage d = disputes[invoiceId];
        if (d.firstJudge != address(0)) revert BadStatus();
        d.firstJudge = msg.sender;
        d.firstRulingRelease = release;
        d.rulingAt = block.timestamp;
        emit RulingMade(invoiceId, msg.sender, release);
    }

    /// Execute the first ruling once the appeal window passed with no appeal.
    function finalizeRuling(uint256 invoiceId, bytes calldata mldsaSignature) external {
        Invoice storage inv = invoices[invoiceId];
        Dispute storage d = disputes[invoiceId];
        if (inv.status != Status.Disputed) revert BadStatus();
        if (d.firstJudge == address(0)) revert BadStatus();
        if (d.appealed) revert BadStatus();
        if (block.timestamp < d.rulingAt + APPEAL_WINDOW) revert NoAppealWindow();
        _requirePqGuard(invoiceId, "rule", inv.amount, mldsaSignature);
        d.resolved = true;
        if (d.firstRulingRelease) _release(inv);
        else _refund(inv);
    }

    /// Either party may appeal within the window by posting the appeal bond.
    function appeal(uint256 invoiceId) external payable {
        Invoice storage inv = invoices[invoiceId];
        Dispute storage d = disputes[invoiceId];
        if (msg.sender != inv.buyer && msg.sender != inv.merchant) revert NotParty();
        if (inv.status != Status.Disputed) revert BadStatus();
        if (d.firstJudge == address(0)) revert BadStatus();
        if (d.appealed) revert AppealAlreadyFiled();
        if (block.timestamp > d.rulingAt + APPEAL_WINDOW) revert NoAppealWindow();
        if (msg.value != APPEAL_BOND) revert WrongBond();
        d.appealed = true;
        d.appellant = msg.sender;
        d.appealBond = msg.value;
        emit AppealFiled(invoiceId, msg.sender);
    }

    /// Final ruling by a DIFFERENT bonded judge. Executes immediately and is
    /// final. If it overturns the first ruling, the first judge's bond is
    /// slashed: half to the appellant, half stays bonded.
    function ruleAppeal(uint256 invoiceId, bool release, bytes calldata mldsaSignature) external {
        Invoice storage inv = invoices[invoiceId];
        Dispute storage d = disputes[invoiceId];
        if (!judges[msg.sender]) revert NotJudge();
        if (inv.status != Status.Disputed) revert BadStatus();
        if (!d.appealed) revert BadStatus();
        if (d.resolved) revert BadStatus();
        if (msg.sender == d.firstJudge) revert SameJudge();
        if (msg.sender == inv.buyer || msg.sender == inv.merchant) revert NotParty();
        _requirePqGuard(invoiceId, "rule-appeal", inv.amount, mldsaSignature);
        d.appealJudge = msg.sender;
        d.resolved = true;
        if (release != d.firstRulingRelease) {
            // First ruling overturned: slash half the first judge's bond to
            // the appellant, and return the appeal bond to the appellant.
            uint256 slash = judgeBond[d.firstJudge] / 2;
            judgeBond[d.firstJudge] -= slash;
            (bool ok1,) = payable(d.appellant).call{value: slash + d.appealBond}("");
            if (!ok1) revert TransferFailed();
            emit JudgeSlashed(d.firstJudge, d.appellant, slash);
        } else {
            // First ruling confirmed: the appeal bond compensates the first judge.
            (bool ok2,) = payable(d.firstJudge).call{value: d.appealBond}("");
            if (!ok2) revert TransferFailed();
        }
        if (release) _release(inv);
        else _refund(inv);
    }

    // ---- subscriptions (recurring invoices) ----

    function createSubscription(
        address buyer,
        uint256 amount,
        uint256 periods,
        uint256 intervalSeconds,
        bytes32 category,
        string calldata memo
    ) external returns (uint256 id) {
        if (!merchants[msg.sender].registered) revert NotMerchant();
        if (periods == 0) revert BadStatus();
        id = nextSubscriptionId++;
        subscriptions[id] = Subscription({
            id: id,
            merchant: msg.sender,
            buyer: buyer,
            amount: amount,
            periods: periods,
            periodsPaid: 0,
            intervalSeconds: intervalSeconds,
            nextDue: block.timestamp,
            category: category,
            memo: memo,
            active: true
        });
        emit SubscriptionCreated(id, msg.sender, buyer, periods);
    }

    function mintPeriodInvoice(uint256 subscriptionId) external returns (uint256 invoiceId) {
        Subscription storage sub = subscriptions[subscriptionId];
        if (!sub.active) revert BadStatus();
        if (sub.periodsPaid >= sub.periods) revert BadStatus();
        if (block.timestamp < sub.nextDue) revert NotDue();
        invoiceId = nextInvoiceId++;
        invoices[invoiceId] = Invoice({
            id: invoiceId,
            merchant: sub.merchant,
            buyer: sub.buyer,
            amount: sub.amount,
            expiry: block.timestamp + sub.intervalSeconds,
            paidAt: 0,
            autoReleaseAt: 0,
            category: sub.category,
            memo: sub.memo,
            status: Status.Pending,
            subscriptionId: subscriptionId
        });
        sub.periodsPaid += 1;
        sub.nextDue = block.timestamp + sub.intervalSeconds;
        if (sub.periodsPaid >= sub.periods) sub.active = false;
        subscriptionInvoices[subscriptionId] = invoiceId;
        emit PeriodInvoiceCreated(subscriptionId, invoiceId);
        emit InvoiceCreated(invoiceId, sub.merchant, sub.buyer, sub.amount, sub.category);
    }
}
