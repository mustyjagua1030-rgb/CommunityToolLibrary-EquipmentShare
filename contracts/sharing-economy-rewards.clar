;; Sharing Economy Rewards Contract
;; Manages token incentives for tool donors, instructors, and responsible borrowers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-insufficient-balance (err u402))
(define-constant err-already-claimed (err u403))
(define-constant err-invalid-amount (err u404))
(define-constant err-unauthorized (err u405))

;; Reward amounts
(define-constant donation-reward-amount u1000)
(define-constant instructor-reward-amount u500)
(define-constant borrower-reward-amount u100)
(define-constant maintenance-reward-amount u200)
(define-constant bonus-excellent-condition u50)

;; Data Variables
(define-data-var total-rewards-distributed uint u0)
(define-data-var reward-pool-balance uint u1000000)
(define-data-var total-participants uint u0)
(define-data-var donation-reward-nonce uint u0)
(define-data-var instructor-reward-nonce uint u0)
(define-data-var borrower-reward-nonce uint u0)
(define-data-var maintenance-reward-nonce uint u0)

;; Data Maps
(define-map user-rewards
  { user: principal }
  {
    total-earned: uint,
    total-claimed: uint,
    pending-rewards: uint,
    reputation-score: uint,
    last-reward-date: (optional uint),
    bonus-multiplier: uint
  }
)

(define-map reward-history
  { user: principal, reward-id: uint }
  {
    reward-type: (string-ascii 64),
    amount: uint,
    earned-at: uint,
    claimed: bool,
    reason: (string-ascii 256)
  }
)

(define-map tool-donor-rewards
  { user: principal, tool-id: uint }
  {
    base-reward: uint,
    bonus-rewards: uint,
    total-donations: uint,
    quality-bonus: uint
  }
)

(define-map instructor-rewards
  { instructor: principal }
  {
    total-workshops: uint,
    total-students: uint,
    total-earned: uint,
    rating-bonus: uint,
    teaching-hours: uint
  }
)

(define-map borrower-reputation
  { borrower: principal }
  {
    on-time-returns: uint,
    late-returns: uint,
    condition-maintained: uint,
    condition-degraded: uint,
    reputation-score: uint,
    total-rewards: uint
  }
)

(define-map reward-milestones
  { milestone-type: (string-ascii 64), level: uint }
  {
    required-count: uint,
    reward-amount: uint,
    description: (string-ascii 256)
  }
)

(define-map community-contribution-score
  { user: principal }
  {
    tools-donated: uint,
    workshops-taught: uint,
    successful-borrows: uint,
    maintenance-completed: uint,
    total-contribution-score: uint
  }
)

(define-map seasonal-bonuses
  { season: uint, user: principal }
  {
    bonus-earned: uint,
    claimed: bool,
    season-start: uint,
    season-end: uint
  }
)

;; Read-only functions
(define-read-only (get-user-rewards (user principal))
  (map-get? user-rewards { user: user })
)

(define-read-only (get-reward-history (user principal) (reward-id uint))
  (map-get? reward-history { user: user, reward-id: reward-id })
)

(define-read-only (get-tool-donor-rewards (user principal) (tool-id uint))
  (map-get? tool-donor-rewards { user: user, tool-id: tool-id })
)

(define-read-only (get-instructor-rewards (instructor principal))
  (map-get? instructor-rewards { instructor: instructor })
)

(define-read-only (get-borrower-reputation (borrower principal))
  (map-get? borrower-reputation { borrower: borrower })
)

(define-read-only (get-community-contribution (user principal))
  (map-get? community-contribution-score { user: user })
)

(define-read-only (get-total-rewards-distributed)
  (ok (var-get total-rewards-distributed))
)

(define-read-only (get-reward-pool-balance)
  (ok (var-get reward-pool-balance))
)

(define-read-only (get-pending-rewards (user principal))
  (match (map-get? user-rewards { user: user })
    rewards (ok (get pending-rewards rewards))
    (ok u0)
  )
)

(define-read-only (calculate-reputation-bonus (user principal))
  (match (map-get? user-rewards { user: user })
    rewards (ok (* (get reputation-score rewards) u10))
    (ok u0)
  )
)

;; Public functions
(define-public (reward-tool-donation (donor principal) (tool-id uint) (quality-rating uint))
  (begin
    (asserts! (<= quality-rating u5) err-invalid-amount)
    (ok true)
  )
)

(define-public (reward-workshop-instructor (instructor principal) (workshop-id uint) (students-count uint))
  (begin
    (asserts! (> students-count u0) err-invalid-amount)
    (ok true)
  )
)
(define-public (reward-responsible-borrower 
  (borrower principal) 
  (on-time bool) 
  (condition-maintained bool)
)
  (let
    (
      (borrower-stats (default-to 
        { on-time-returns: u0, late-returns: u0, condition-maintained: u0, condition-degraded: u0, reputation-score: u0, total-rewards: u0 }
        (map-get? borrower-reputation { borrower: borrower })))
    )
    (map-set borrower-reputation
      { borrower: borrower }
      {
        on-time-returns: (if on-time (+ (get on-time-returns borrower-stats) u1) (get on-time-returns borrower-stats)),
        late-returns: (if on-time (get late-returns borrower-stats) (+ (get late-returns borrower-stats) u1)),
        condition-maintained: (if condition-maintained (+ (get condition-maintained borrower-stats) u1) (get condition-maintained borrower-stats)),
        condition-degraded: (if condition-maintained (get condition-degraded borrower-stats) (+ (get condition-degraded borrower-stats) u1)),
        reputation-score: (+ (get reputation-score borrower-stats) u5),
        total-rewards: (+ (get total-rewards borrower-stats) u100)
      }
    )
    (ok true)
  )
)

(define-public (claim-rewards)
  (let
    (
      (user-reward-data (unwrap! (map-get? user-rewards { user: tx-sender }) err-not-found))
      (pending (get pending-rewards user-reward-data))
    )
    (asserts! (> pending u0) err-invalid-amount)
    (asserts! (<= pending (var-get reward-pool-balance)) err-insufficient-balance)
    
    (map-set user-rewards
      { user: tx-sender }
      (merge user-reward-data {
        total-claimed: (+ (get total-claimed user-reward-data) pending),
        pending-rewards: u0
      })
    )
    
    (var-set reward-pool-balance (- (var-get reward-pool-balance) pending))
    (ok pending)
  )
)

(define-public (set-bonus-multiplier (user principal) (multiplier uint))
  (let
    (
      (user-data (default-to 
        { total-earned: u0, total-claimed: u0, pending-rewards: u0, reputation-score: u0, last-reward-date: none, bonus-multiplier: u1 }
        (map-get? user-rewards { user: user })))
    )
    (asserts! (<= multiplier u5) err-invalid-amount)
    (map-set user-rewards
      { user: user }
      (merge user-data { bonus-multiplier: multiplier })
    )
    (ok true)
  )
)

(define-public (reward-maintenance-completion (user principal))
  (let
    (
      (contrib-score (default-to 
        { tools-donated: u0, workshops-taught: u0, successful-borrows: u0, maintenance-completed: u0, total-contribution-score: u0 }
        (map-get? community-contribution-score { user: user })))
    )
    (map-set community-contribution-score
      { user: user }
      (merge contrib-score {
        maintenance-completed: (+ (get maintenance-completed contrib-score) u1),
        total-contribution-score: (+ (get total-contribution-score contrib-score) u3)
      })
    )
    (ok true)
  )
)

(define-public (update-contribution-score (user principal) (contribution-type (string-ascii 64)))
  (let
    (
      (current-score (default-to 
        { tools-donated: u0, workshops-taught: u0, successful-borrows: u0, maintenance-completed: u0, total-contribution-score: u0 }
        (map-get? community-contribution-score { user: user })))
    )
    (if (is-eq contribution-type "tools-donated")
      (map-set community-contribution-score
        { user: user }
        (merge current-score {
          tools-donated: (+ (get tools-donated current-score) u1),
          total-contribution-score: (+ (get total-contribution-score current-score) u10)
        })
      )
      (if (is-eq contribution-type "workshops-taught")
        (map-set community-contribution-score
          { user: user }
          (merge current-score {
            workshops-taught: (+ (get workshops-taught current-score) u1),
            total-contribution-score: (+ (get total-contribution-score current-score) u15)
          })
        )
        (if (is-eq contribution-type "successful-borrows")
          (map-set community-contribution-score
            { user: user }
            (merge current-score {
              successful-borrows: (+ (get successful-borrows current-score) u1),
              total-contribution-score: (+ (get total-contribution-score current-score) u5)
            })
          )
          (map-set community-contribution-score
            { user: user }
            (merge current-score {
              maintenance-completed: (+ (get maintenance-completed current-score) u1),
              total-contribution-score: (+ (get total-contribution-score current-score) u3)
            })
          )
        )
      )
    )
    (ok true)
  )
)

