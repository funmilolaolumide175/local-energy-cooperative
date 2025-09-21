;; Local Energy Cooperative - Energy Governance Contract
;; Democratic decision-making for energy infrastructure investments and cooperative governance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-voting-closed (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-insufficient-stake (err u107))
(define-constant err-proposal-expired (err u108))

;; Data Variables
(define-data-var next-member-id uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var next-board-term-id uint u1)
(define-data-var minimum-stake uint u1000000) ;; 1 STX minimum stake
(define-data-var voting-period uint u20160) ;; ~2 weeks in blocks
(define-data-var quorum-threshold uint u50) ;; 50% participation required
(define-data-var approval-threshold uint u60) ;; 60% approval required

;; Data Maps
(define-map cooperative-members
  { member-id: uint }
  {
    principal: principal,
    name: (string-ascii 50),
    member-type: (string-ascii 20), ;; "resident", "business", "producer"
    contact-info: (string-ascii 100),
    stake-amount: uint,
    join-date: uint,
    voting-power: uint,
    active: bool,
    board-eligible: bool
  }
)

(define-map member-by-principal
  { principal: principal }
  { member-id: uint }
)

(define-map governance-proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: (string-ascii 30), ;; "infrastructure", "policy", "budget", "membership"
    investment-amount: (optional uint),
    voting-start: uint,
    voting-end: uint,
    yes-votes: uint,
    no-votes: uint,
    total-voters: uint,
    status: (string-ascii 20), ;; "active", "passed", "rejected", "executed"
    execution-date: (optional uint),
    required-budget: (optional uint)
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool, ;; true for yes, false for no
    voting-power: uint,
    vote-time: uint
  }
)

(define-map board-members
  { term-id: uint, seat-number: uint }
  {
    member-principal: principal,
    member-name: (string-ascii 50),
    position: (string-ascii 30), ;; "chair", "treasurer", "secretary", "member"
    term-start: uint,
    term-end: uint,
    elected-votes: uint,
    active: bool
  }
)

(define-map board-elections
  { election-id: uint }
  {
    seat-number: uint,
    candidates: (list 10 principal),
    election-start: uint,
    election-end: uint,
    total-votes: uint,
    status: (string-ascii 20), ;; "active", "completed", "cancelled"
    winner: (optional principal)
  }
)

(define-map election-votes
  { election-id: uint, voter: principal }
  {
    candidate: principal,
    voting-power: uint,
    vote-time: uint
  }
)

(define-map budget-allocations
  { budget-id: uint }
  {
    category: (string-ascii 50), ;; "infrastructure", "maintenance", "operations", "reserves"
    allocated-amount: uint,
    spent-amount: uint,
    allocation-date: uint,
    approved-by-proposal: uint,
    active: bool
  }
)

;; Data Variables for ID tracking
(define-data-var next-election-id uint u1)
(define-data-var next-budget-id uint u1)

;; Public Functions

;; Register as a cooperative member
(define-public (register-member (name (string-ascii 50)) (member-type (string-ascii 20)) (contact-info (string-ascii 100)))
  (let
    (
      (member-id (var-get next-member-id))
      (current-time u1000000)
    )
    (asserts! (is-none (map-get? member-by-principal {principal: tx-sender})) err-already-exists)
    (asserts! (or (is-eq member-type "resident") (or (is-eq member-type "business") (is-eq member-type "producer"))) err-invalid-status)
    
    ;; Create member record
    (map-set cooperative-members
      {member-id: member-id}
      {
        principal: tx-sender,
        name: name,
        member-type: member-type,
        contact-info: contact-info,
        stake-amount: u0,
        join-date: current-time,
        voting-power: u1, ;; Base voting power
        active: true,
        board-eligible: false
      }
    )
    
    ;; Map principal to member ID
    (map-set member-by-principal
      {principal: tx-sender}
      {member-id: member-id}
    )
    
    ;; Increment member ID counter
    (var-set next-member-id (+ member-id u1))
    
    (ok member-id)
  )
)

;; Submit governance proposal
(define-public (submit-proposal (title (string-ascii 100)) (description (string-ascii 500)) (proposal-type (string-ascii 30)) (investment-amount (optional uint)))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (current-time u1000000)
      (member-data (unwrap! (get-member-by-principal tx-sender) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    
    ;; Create proposal
    (map-set governance-proposals
      {proposal-id: proposal-id}
      {
        proposer: tx-sender,
        title: title,
        description: description,
        proposal-type: proposal-type,
        investment-amount: investment-amount,
        voting-start: current-time,
        voting-end: (+ current-time (var-get voting-period)),
        yes-votes: u0,
        no-votes: u0,
        total-voters: u0,
        status: "active",
        execution-date: none,
        required-budget: investment-amount
      }
    )
    
    ;; Increment proposal ID
    (var-set next-proposal-id (+ proposal-id u1))
    
    (ok proposal-id)
  )
)

;; Cast vote on governance proposal
(define-public (cast-vote (proposal-id uint) (vote bool))
  (let
    (
      (proposal (unwrap! (map-get? governance-proposals {proposal-id: proposal-id}) err-not-found))
      (member-data (unwrap! (get-member-by-principal tx-sender) err-not-found))
      (current-time u1000000)
      (voting-power (get voting-power member-data))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (is-eq (get status proposal) "active") err-voting-closed)
    (asserts! (< current-time (get voting-end proposal)) err-proposal-expired)
    (asserts! (is-none (map-get? proposal-votes {proposal-id: proposal-id, voter: tx-sender})) err-already-voted)
    
    ;; Record vote
    (map-set proposal-votes
      {proposal-id: proposal-id, voter: tx-sender}
      {
        vote: vote,
        voting-power: voting-power,
        vote-time: current-time
      }
    )
    
    ;; Update proposal vote counts
    (if vote
      (map-set governance-proposals
        {proposal-id: proposal-id}
        (merge proposal {
          yes-votes: (+ (get yes-votes proposal) voting-power),
          total-voters: (+ (get total-voters proposal) u1)
        })
      )
      (map-set governance-proposals
        {proposal-id: proposal-id}
        (merge proposal {
          no-votes: (+ (get no-votes proposal) voting-power),
          total-voters: (+ (get total-voters proposal) u1)
        })
      )
    )
    
    (ok true)
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? governance-proposals {proposal-id: proposal-id}) err-not-found))
      (current-time u1000000)
      (total-members (- (var-get next-member-id) u1))
      (participation-rate (/ (* (get total-voters proposal) u100) total-members))
      (approval-rate (/ (* (get yes-votes proposal) u100) (+ (get yes-votes proposal) (get no-votes proposal))))
    )
    (asserts! (is-eq (get status proposal) "active") err-invalid-status)
    (asserts! (> current-time (get voting-end proposal)) err-voting-closed)
    (asserts! (>= participation-rate (var-get quorum-threshold)) err-invalid-status)
    
    ;; Check if proposal passed
    (if (>= approval-rate (var-get approval-threshold))
      (begin
        ;; Mark proposal as passed
        (map-set governance-proposals
          {proposal-id: proposal-id}
          (merge proposal {
            status: "passed",
            execution-date: (some current-time)
          })
        )
        
        ;; Execute based on proposal type
        (if (is-eq (get proposal-type proposal) "budget")
          (begin (unwrap-panic (allocate-budget proposal-id)) true)
          (if (is-eq (get proposal-type proposal) "infrastructure")
            (begin (unwrap-panic (approve-infrastructure-investment proposal-id)) true)
            true ;; Other proposal types handled elsewhere
          )
        )
        
        (ok "passed")
      )
      (begin
        ;; Mark proposal as rejected
        (map-set governance-proposals
          {proposal-id: proposal-id}
          (merge proposal {status: "rejected"})
        )
        (ok "rejected")
      )
    )
  )
)

;; Nominate candidate for board election
(define-public (nominate-board-candidate (candidate principal) (seat-number uint))
  (let
    (
      (member-data (unwrap! (get-member-by-principal tx-sender) err-not-found))
      (candidate-data (unwrap! (get-member-by-principal candidate) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (get board-eligible candidate-data) err-unauthorized)
    
    ;; TODO: Add candidate to current election for the seat
    ;; This would require more complex election management
    
    (ok true)
  )
)

;; Increase member stake (affects voting power)
(define-public (increase-stake (additional-stake uint))
  (let
    (
      (member-data (unwrap! (get-member-by-principal tx-sender) err-not-found))
      (member-id (unwrap! (get member-id (map-get? member-by-principal {principal: tx-sender})) err-not-found))
      (new-stake (+ (get stake-amount member-data) additional-stake))
      (new-voting-power (+ u1 (/ new-stake u1000000))) ;; 1 base + 1 per STX
    )
    (asserts! (get active member-data) err-unauthorized)
    
    ;; Update member stake and voting power
    (map-set cooperative-members
      {member-id: member-id}
      (merge member-data {
        stake-amount: new-stake,
        voting-power: new-voting-power,
        board-eligible: (>= new-stake (var-get minimum-stake))
      })
    )
    
    (ok new-voting-power)
  )
)

;; Private Helper Functions

(define-private (allocate-budget (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? governance-proposals {proposal-id: proposal-id}) err-not-found))
      (budget-id (var-get next-budget-id))
      (current-time u1000000)
    )
    ;; Create budget allocation
    (map-set budget-allocations
      {budget-id: budget-id}
      {
        category: "infrastructure", ;; Default category
        allocated-amount: (default-to u0 (get investment-amount proposal)),
        spent-amount: u0,
        allocation-date: current-time,
        approved-by-proposal: proposal-id,
        active: true
      }
    )
    
    (var-set next-budget-id (+ budget-id u1))
    (ok budget-id)
  )
)

(define-private (approve-infrastructure-investment (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? governance-proposals {proposal-id: proposal-id}) err-not-found))
    )
    ;; Mark proposal as ready for infrastructure implementation
    (map-set governance-proposals
      {proposal-id: proposal-id}
      (merge proposal {status: "executed"})
    )
    (ok true)
  )
)

(define-private (get-member-by-principal (member-principal principal))
  (match (map-get? member-by-principal {principal: member-principal})
    member-ref (map-get? cooperative-members {member-id: (get member-id member-ref)})
    none
  )
)

;; Read-only Functions

(define-read-only (get-member (member-id uint))
  (map-get? cooperative-members {member-id: member-id})
)

(define-read-only (get-member-info (member-principal principal))
  (get-member-by-principal member-principal)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? governance-proposals {proposal-id: proposal-id})
)

(define-read-only (get-proposal-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-board-member (term-id uint) (seat-number uint))
  (map-get? board-members {term-id: term-id, seat-number: seat-number})
)

(define-read-only (get-budget-allocation (budget-id uint))
  (map-get? budget-allocations {budget-id: budget-id})
)

(define-read-only (get-governance-stats)
  {
    total-members: (- (var-get next-member-id) u1),
    total-proposals: (- (var-get next-proposal-id) u1),
    voting-period: (var-get voting-period),
    quorum-threshold: (var-get quorum-threshold),
    approval-threshold: (var-get approval-threshold),
    minimum-stake: (var-get minimum-stake)
  }
)

(define-read-only (can-vote (member-principal principal) (proposal-id uint))
  (let
    (
      (member-data (get-member-by-principal member-principal))
      (proposal (map-get? governance-proposals {proposal-id: proposal-id}))
      (existing-vote (map-get? proposal-votes {proposal-id: proposal-id, voter: member-principal}))
    )
    (and
      (is-some member-data)
      (is-some proposal)
      (is-none existing-vote)
      (get active (unwrap-panic member-data))
      (is-eq (get status (unwrap-panic proposal)) "active")
    )
  )
)

(define-read-only (get-proposal-results (proposal-id uint))
  (match (map-get? governance-proposals {proposal-id: proposal-id})
    proposal
      (some {
        proposal-id: proposal-id,
        status: (get status proposal),
        yes-votes: (get yes-votes proposal),
        no-votes: (get no-votes proposal),
        total-voters: (get total-voters proposal),
        approval-rate: (if (> (+ (get yes-votes proposal) (get no-votes proposal)) u0)
          (/ (* (get yes-votes proposal) u100) (+ (get yes-votes proposal) (get no-votes proposal)))
          u0
        )
      })
    none
  )
)

;; title: energy-governance
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

