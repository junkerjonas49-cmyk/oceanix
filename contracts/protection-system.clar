;; Protection System Contract
;; Manages marine conservation efforts, tokenized rewards, and governance mechanisms

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_INVALID_INPUT (err u202))
(define-constant ERR_ALREADY_EXISTS (err u203))
(define-constant ERR_INSUFFICIENT_BALANCE (err u204))
(define-constant ERR_VOTING_CLOSED (err u205))
(define-constant ERR_ALREADY_VOTED (err u206))
(define-constant ERR_PROPOSAL_EXPIRED (err u207))

;; Token constants
(define-constant CONSERVATION_TOKEN_NAME "OceaniX Conservation Token")
(define-constant CONSERVATION_TOKEN_SYMBOL "OCT")
(define-constant TOKEN_DECIMALS u6)
(define-constant TOTAL_SUPPLY u1000000000000) ;; 1M tokens with 6 decimals

;; Reward constants
(define-constant BASE_CONSERVATION_REWARD u1000) ;; 0.001 OCT
(define-constant MILESTONE_MULTIPLIER u5)
(define-constant VERIFICATION_REWARD u500)
(define-constant GOVERNANCE_PROPOSAL_COST u10000) ;; 0.01 OCT

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var total-tokens-issued uint u0)
(define-data-var next-activity-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var minimum-quorum uint u1000) ;; Minimum votes needed for proposal

;; Token balances
(define-map token-balances principal uint)

;; Conservation activities tracking
(define-map conservation-activities
  uint ;; activity-id
  {
    actor: principal,
    activity-type: (string-ascii 30),
    description: (string-ascii 200),
    zone-id: uint,
    impact-score: uint,
    tokens-rewarded: uint,
    timestamp: uint,
    verified: bool,
    verifier: (optional principal)
  }
)

;; User conservation statistics
(define-map conservation-stats
  principal
  {
    total-activities: uint,
    total-tokens-earned: uint,
    reputation-score: uint,
    milestone-level: uint,
    last-activity: uint,
    verification-count: uint
  }
)

;; Protected zones management
(define-map protected-zones
  uint ;; zone-id
  {
    name: (string-ascii 50),
    protection-level: uint, ;; 1-5 scale
    restrictions: (string-ascii 100),
    created-at: uint,
    total-violations: uint,
    active-guardians: uint,
    conservation-score: uint
  }
)

;; Governance proposals
(define-map governance-proposals
  uint ;; proposal-id
  {
    proposer: principal,
    title: (string-ascii 80),
    description: (string-ascii 300),
    proposal-type: (string-ascii 30),
    target-zone: (optional uint),
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    created-at: uint,
    voting-ends: uint,
    status: (string-ascii 20), ;; pending, active, passed, rejected, expired
    execution-data: (optional (string-ascii 200))
  }
)

;; Voting records
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool, ;; true = for, false = against
    voting-power: uint,
    timestamp: uint
  }
)

;; Penalties and violations
(define-map violation-records
  { violator: principal, incident-id: uint }
  {
    violation-type: (string-ascii 30),
    zone-id: uint,
    penalty-tokens: uint,
    description: (string-ascii 200),
    timestamp: uint,
    resolved: bool
  }
)

;; Milestone definitions
(define-map milestones
  uint ;; level
  {
    required-activities: uint,
    required-tokens: uint,
    bonus-multiplier: uint,
    title: (string-ascii 30)
  }
)

;; Guardian assignments for protected zones
(define-map zone-guardians
  { zone-id: uint, guardian: principal }
  {
    assigned-at: uint,
    activities-logged: uint,
    effectiveness-score: uint,
    active: bool
  }
)

;; Public functions

;; Initialize milestones (called once by contract owner)
(define-public (initialize-milestones)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (map-set milestones u1 { required-activities: u10, required-tokens: u5000, bonus-multiplier: u2, title: "Ocean Protector" })
    (map-set milestones u2 { required-activities: u25, required-tokens: u15000, bonus-multiplier: u3, title: "Marine Guardian" })
    (map-set milestones u3 { required-activities: u50, required-tokens: u35000, bonus-multiplier: u4, title: "Conservation Champion" })
    (map-set milestones u4 { required-activities: u100, required-tokens: u75000, bonus-multiplier: u5, title: "Ocean Steward" })
    (map-set milestones u5 { required-activities: u200, required-tokens: u150000, bonus-multiplier: u6, title: "Marine Master" })
    (ok true)
  )
)

;; Log a conservation activity
(define-public (log-conservation-activity
    (activity-type (string-ascii 30))
    (description (string-ascii 200))
    (zone-id uint)
    (impact-score uint))
  (let ((activity-id (var-get next-activity-id))
        (reward-amount (calculate-activity-reward impact-score tx-sender)))
    (asserts! (> impact-score u0) ERR_INVALID_INPUT)
    (asserts! (<= impact-score u100) ERR_INVALID_INPUT)
    (map-set conservation-activities activity-id {
      actor: tx-sender,
      activity-type: activity-type,
      description: description,
      zone-id: zone-id,
      impact-score: impact-score,
      tokens-rewarded: reward-amount,
      timestamp: stacks-block-height,
      verified: false,
      verifier: none
    })
    (var-set next-activity-id (+ activity-id u1))
    (update-conservation-stats tx-sender u1 reward-amount)
    (mint-tokens tx-sender reward-amount)
    (ok activity-id)
  )
)

;; Verify a conservation activity (by authorized verifier)
(define-public (verify-activity (activity-id uint) (verified bool))
  (let ((activity-data (map-get? conservation-activities activity-id))
        (verifier-reward (if verified VERIFICATION_REWARD u0)))
    (asserts! (is-some activity-data) ERR_NOT_FOUND)
    (asserts! (or (is-eq tx-sender (var-get contract-owner))
                  (is-authorized-verifier tx-sender)) ERR_UNAUTHORIZED)
    (map-set conservation-activities activity-id
      (merge (unwrap-panic activity-data) {
        verified: verified,
        verifier: (some tx-sender)
      })
    )
    (if verified
      (begin
        (update-verifier-stats tx-sender)
        (mint-tokens tx-sender verifier-reward)
        (ok true)
      )
      (ok false)
    )
  )
)

;; Create a protected zone
(define-public (create-protected-zone
    (zone-id uint)
    (name (string-ascii 50))
    (protection-level uint)
    (restrictions (string-ascii 100)))
  (begin
    (asserts! (or (is-eq tx-sender (var-get contract-owner))
                  (>= (get-user-reputation tx-sender) u50)) ERR_UNAUTHORIZED)
    (asserts! (and (>= protection-level u1) (<= protection-level u5)) ERR_INVALID_INPUT)
    (map-set protected-zones zone-id {
      name: name,
      protection-level: protection-level,
      restrictions: restrictions,
      created-at: stacks-block-height,
      total-violations: u0,
      active-guardians: u0,
      conservation-score: u100
    })
    (ok zone-id)
  )
)

;; Assign guardian to protected zone
(define-public (assign-zone-guardian (zone-id uint) (guardian principal))
  (let ((zone-data (map-get? protected-zones zone-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-some zone-data) ERR_NOT_FOUND)
    (asserts! (>= (get-user-reputation guardian) u25) ERR_UNAUTHORIZED)
    (map-set zone-guardians
      { zone-id: zone-id, guardian: guardian }
      {
        assigned-at: stacks-block-height,
        activities-logged: u0,
        effectiveness-score: u100,
        active: true
      }
    )
    (map-set protected-zones zone-id
      (merge (unwrap-panic zone-data) {
        active-guardians: (+ (get active-guardians (unwrap-panic zone-data)) u1)
      })
    )
    (ok true)
  )
)

;; Report a violation
(define-public (report-violation
    (violator principal)
    (incident-id uint)
    (violation-type (string-ascii 30))
    (zone-id uint)
    (penalty-amount uint)
    (description (string-ascii 200)))
  (let ((zone-data (map-get? protected-zones zone-id)))
    (asserts! (or (is-eq tx-sender (var-get contract-owner))
                  (is-zone-guardian tx-sender zone-id)) ERR_UNAUTHORIZED)
    (asserts! (is-some zone-data) ERR_NOT_FOUND)
    (map-set violation-records
      { violator: violator, incident-id: incident-id }
      {
        violation-type: violation-type,
        zone-id: zone-id,
        penalty-tokens: penalty-amount,
        description: description,
        timestamp: stacks-block-height,
        resolved: false
      }
    )
    (deduct-tokens violator penalty-amount)
    (map-set protected-zones zone-id
      (merge (unwrap-panic zone-data) {
        total-violations: (+ (get total-violations (unwrap-panic zone-data)) u1),
        conservation-score: (max (- (get conservation-score (unwrap-panic zone-data)) u5) u0)
      })
    )
    (ok true)
  )
)

;; Create a governance proposal
(define-public (create-proposal
    (title (string-ascii 80))
    (description (string-ascii 300))
    (proposal-type (string-ascii 30))
    (target-zone (optional uint))
    (voting-duration uint))
  (let ((proposal-id (var-get next-proposal-id))
        (proposer-balance (get-balance tx-sender)))
    (asserts! (>= proposer-balance GOVERNANCE_PROPOSAL_COST) ERR_INSUFFICIENT_BALANCE)
    (asserts! (> voting-duration u0) ERR_INVALID_INPUT)
    (deduct-tokens tx-sender GOVERNANCE_PROPOSAL_COST)
    (map-set governance-proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      proposal-type: proposal-type,
      target-zone: target-zone,
      votes-for: u0,
      votes-against: u0,
      total-votes: u0,
      created-at: stacks-block-height,
      voting-ends: (+ stacks-block-height voting-duration),
      status: "active",
      execution-data: none
    })
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on a governance proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let ((proposal-data (map-get? governance-proposals proposal-id))
        (voter-balance (get-balance tx-sender))
        (voting-power (min voter-balance u10000))) ;; Cap voting power
    (asserts! (is-some proposal-data) ERR_NOT_FOUND)
    (asserts! (< stacks-block-height (get voting-ends (unwrap-panic proposal-data))) ERR_VOTING_CLOSED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    (asserts! (> voting-power u0) ERR_INSUFFICIENT_BALANCE)
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote: vote-for,
        voting-power: voting-power,
        timestamp: stacks-block-height
      }
    )
    (update-proposal-votes proposal-id vote-for voting-power)
    (ok true)
  )
)

;; Execute a passed proposal
(define-public (execute-proposal (proposal-id uint))
  (let ((proposal-data (map-get? governance-proposals proposal-id)))
    (asserts! (is-some proposal-data) ERR_NOT_FOUND)
    (asserts! (>= stacks-block-height (get voting-ends (unwrap-panic proposal-data))) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status (unwrap-panic proposal-data)) "active") ERR_PROPOSAL_EXPIRED)
    (let ((final-status (calculate-proposal-result proposal-id)))
      (map-set governance-proposals proposal-id
        (merge (unwrap-panic proposal-data) { status: final-status })
      )
      (ok final-status)
    )
  )
)

;; Read-only functions

;; Get token balance
(define-read-only (get-balance (user principal))
  (default-to u0 (map-get? token-balances user))
)

;; Get conservation activity details
(define-read-only (get-conservation-activity (activity-id uint))
  (map-get? conservation-activities activity-id)
)

;; Get user conservation statistics
(define-read-only (get-conservation-stats (user principal))
  (map-get? conservation-stats user)
)

;; Get protected zone information
(define-read-only (get-protected-zone (zone-id uint))
  (map-get? protected-zones zone-id)
)

;; Get governance proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? governance-proposals proposal-id)
)

;; Get vote information
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get user reputation score
(define-read-only (get-user-reputation (user principal))
  (match (map-get? conservation-stats user)
    stats (get reputation-score stats)
    u0
  )
)

;; Check if user is authorized verifier
(define-read-only (is-authorized-verifier (user principal))
  (>= (get-user-reputation user) u30)
)

;; Check if user is zone guardian
(define-read-only (is-zone-guardian (user principal) (zone-id uint))
  (match (map-get? zone-guardians { zone-id: zone-id, guardian: user })
    guardian-data (get active guardian-data)
    false
  )
)

;; Get current milestone level for user
(define-read-only (get-user-milestone-level (user principal))
  (match (map-get? conservation-stats user)
    stats (get milestone-level stats)
    u0
  )
)

;; Private functions

;; Calculate reward for conservation activity
(define-private (calculate-activity-reward (impact-score uint) (actor principal))
  (let ((base-reward (* BASE_CONSERVATION_REWARD impact-score))
        (milestone-level (get-user-milestone-level actor)))
    (if (> milestone-level u0)
      (match (map-get? milestones milestone-level)
        milestone-data (* base-reward (get bonus-multiplier milestone-data))
        base-reward
      )
      base-reward
    )
  )
)

;; Mint tokens to user
(define-private (mint-tokens (recipient principal) (amount uint))
  (let ((current-balance (get-balance recipient))
        (new-balance (+ current-balance amount)))
    (map-set token-balances recipient new-balance)
    (var-set total-tokens-issued (+ (var-get total-tokens-issued) amount))
    true
  )
)

;; Deduct tokens from user
(define-private (deduct-tokens (user principal) (amount uint))
  (let ((current-balance (get-balance user)))
    (if (>= current-balance amount)
      (begin
        (map-set token-balances user (- current-balance amount))
        true
      )
      false
    )
  )
)

;; Update conservation statistics
(define-private (update-conservation-stats (user principal) (activities uint) (tokens uint))
  (let ((current-stats (default-to {
          total-activities: u0,
          total-tokens-earned: u0,
          reputation-score: u10,
          milestone-level: u0,
          last-activity: u0,
          verification-count: u0
        } (map-get? conservation-stats user))))
    (let ((new-stats (merge current-stats {
            total-activities: (+ (get total-activities current-stats) activities),
            total-tokens-earned: (+ (get total-tokens-earned current-stats) tokens),
            reputation-score: (min (+ (get reputation-score current-stats) u1) u100),
            last-activity: stacks-block-height,
            milestone-level: (calculate-milestone-level 
                            (+ (get total-activities current-stats) activities)
                            (+ (get total-tokens-earned current-stats) tokens))
          })))
      (map-set conservation-stats user new-stats)
    )
  )
)

;; Update verifier statistics
(define-private (update-verifier-stats (verifier principal))
  (let ((current-stats (default-to {
          total-activities: u0,
          total-tokens-earned: u0,
          reputation-score: u10,
          milestone-level: u0,
          last-activity: u0,
          verification-count: u0
        } (map-get? conservation-stats verifier))))
    (map-set conservation-stats verifier
      (merge current-stats {
        verification-count: (+ (get verification-count current-stats) u1),
        reputation-score: (min (+ (get reputation-score current-stats) u2) u100)
      })
    )
  )
)

;; Calculate milestone level based on activities and tokens
(define-private (calculate-milestone-level (activities uint) (tokens uint))
  (if (and (>= activities u200) (>= tokens u150000)) u5
    (if (and (>= activities u100) (>= tokens u75000)) u4
      (if (and (>= activities u50) (>= tokens u35000)) u3
        (if (and (>= activities u25) (>= tokens u15000)) u2
          (if (and (>= activities u10) (>= tokens u5000)) u1
            u0
          )
        )
      )
    )
  )
)

;; Update proposal vote counts
(define-private (update-proposal-votes (proposal-id uint) (vote-for bool) (voting-power uint))
  (let ((proposal-data (unwrap-panic (map-get? governance-proposals proposal-id))))
    (map-set governance-proposals proposal-id
      (merge proposal-data {
        votes-for: (if vote-for (+ (get votes-for proposal-data) voting-power) (get votes-for proposal-data)),
        votes-against: (if vote-for (get votes-against proposal-data) (+ (get votes-against proposal-data) voting-power)),
        total-votes: (+ (get total-votes proposal-data) voting-power)
      })
    )
  )
)

;; Calculate proposal result
(define-private (calculate-proposal-result (proposal-id uint))
  (let ((proposal-data (unwrap-panic (map-get? governance-proposals proposal-id)))
        (total-votes (get total-votes proposal-data))
        (votes-for (get votes-for proposal-data)))
    (if (>= total-votes (var-get minimum-quorum))
      (if (> (* votes-for u2) total-votes) "passed" "rejected")
      "rejected"
    )
  )
)

;; Utility function for safe subtraction
(define-private (max (a uint) (b uint))
  (if (> a b) a b)
)

(define-private (min (a uint) (b uint))
  (if (< a b) a b)
)

