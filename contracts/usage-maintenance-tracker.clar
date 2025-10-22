;; Usage and Maintenance Tracker Contract
;; Logs borrowing history, schedules maintenance, and coordinates repairs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-borrowed (err u203))
(define-constant err-not-borrowed (err u204))
(define-constant err-invalid-dates (err u205))
(define-constant err-maintenance-overdue (err u206))

;; Maintenance status: 1=Scheduled, 2=InProgress, 3=Completed, 4=Overdue
;; Repair status: 1=Requested, 2=Approved, 3=InProgress, 4=Completed, 5=Rejected

;; Data Variables
(define-data-var borrow-id-nonce uint u0)
(define-data-var maintenance-id-nonce uint u0)
(define-data-var repair-id-nonce uint u0)
(define-data-var total-borrows uint u0)
(define-data-var active-borrows uint u0)

;; Data Maps
(define-map borrowing-records
  { borrow-id: uint }
  {
    tool-id: uint,
    borrower: principal,
    tool-owner: principal,
    borrowed-at: uint,
    due-date: uint,
    returned-at: (optional uint),
    is-active: bool,
    usage-hours: uint,
    condition-before: uint,
    condition-after: (optional uint)
  }
)

(define-map user-borrow-history
  { borrower: principal, borrow-id: uint }
  { tool-id: uint, timestamp: uint }
)

(define-map tool-borrow-count
  { tool-id: uint }
  { total-borrows: uint, total-usage-hours: uint }
)

(define-map maintenance-schedules
  { maintenance-id: uint }
  {
    tool-id: uint,
    scheduled-date: uint,
    maintenance-type: (string-ascii 64),
    description: (string-ascii 256),
    status: uint,
    completed-at: (optional uint),
    performed-by: (optional principal),
    cost: uint
  }
)

(define-map tool-maintenance-history
  { tool-id: uint, maintenance-id: uint }
  { completed: bool }
)

(define-map repair-requests
  { repair-id: uint }
  {
    tool-id: uint,
    requester: principal,
    issue-description: (string-ascii 256),
    priority: uint,
    status: uint,
    requested-at: uint,
    approved-at: (optional uint),
    completed-at: (optional uint),
    estimated-cost: uint,
    actual-cost: (optional uint)
  }
)

(define-map replacement-tracking
  { tool-id: uint }
  {
    needs-replacement: bool,
    reason: (string-ascii 256),
    requested-at: uint,
    approved: bool
  }
)

;; Read-only functions
(define-read-only (get-borrow-record (borrow-id uint))
  (map-get? borrowing-records { borrow-id: borrow-id })
)

(define-read-only (get-maintenance-schedule (maintenance-id uint))
  (map-get? maintenance-schedules { maintenance-id: maintenance-id })
)

(define-read-only (get-repair-request (repair-id uint))
  (map-get? repair-requests { repair-id: repair-id })
)

(define-read-only (get-tool-borrow-stats (tool-id uint))
  (map-get? tool-borrow-count { tool-id: tool-id })
)

(define-read-only (get-total-borrows)
  (ok (var-get total-borrows))
)

(define-read-only (get-active-borrows)
  (ok (var-get active-borrows))
)

(define-read-only (is-tool-borrowed (tool-id uint))
  (let
    (
      (stats (map-get? tool-borrow-count { tool-id: tool-id }))
    )
    (ok (is-some stats))
  )
)

(define-read-only (get-replacement-status (tool-id uint))
  (map-get? replacement-tracking { tool-id: tool-id })
)

;; Public functions
(define-public (borrow-tool
  (tool-id uint)
  (tool-owner principal)
  (due-date uint)
  (condition-rating uint)
)
  (let
    (
      (new-borrow-id (+ (var-get borrow-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (> due-date current-block) err-invalid-dates)
    (asserts! (<= condition-rating u5) err-invalid-dates)
    
    (map-set borrowing-records
      { borrow-id: new-borrow-id }
      {
        tool-id: tool-id,
        borrower: tx-sender,
        tool-owner: tool-owner,
        borrowed-at: current-block,
        due-date: due-date,
        returned-at: none,
        is-active: true,
        usage-hours: u0,
        condition-before: condition-rating,
        condition-after: none
      }
    )
    
    (map-set user-borrow-history
      { borrower: tx-sender, borrow-id: new-borrow-id }
      { tool-id: tool-id, timestamp: current-block }
    )
    
    (let
      (
        (current-stats (default-to { total-borrows: u0, total-usage-hours: u0 }
                                    (map-get? tool-borrow-count { tool-id: tool-id })))
      )
      (map-set tool-borrow-count
        { tool-id: tool-id }
        { 
          total-borrows: (+ (get total-borrows current-stats) u1),
          total-usage-hours: (get total-usage-hours current-stats)
        }
      )
    )
    
    (var-set borrow-id-nonce new-borrow-id)
    (var-set total-borrows (+ (var-get total-borrows) u1))
    (var-set active-borrows (+ (var-get active-borrows) u1))
    
    (ok new-borrow-id)
  )
)

(define-public (return-tool
  (borrow-id uint)
  (usage-hours uint)
  (condition-after uint)
)
  (let
    (
      (borrow-record (unwrap! (map-get? borrowing-records { borrow-id: borrow-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get borrower borrow-record)) err-unauthorized)
    (asserts! (get is-active borrow-record) err-not-borrowed)
    (asserts! (<= condition-after u5) err-invalid-dates)
    
    (map-set borrowing-records
      { borrow-id: borrow-id }
      (merge borrow-record {
        returned-at: (some current-block),
        is-active: false,
        usage-hours: usage-hours,
        condition-after: (some condition-after)
      })
    )
    
    (let
      (
        (tool-id (get tool-id borrow-record))
        (current-stats (unwrap! (map-get? tool-borrow-count { tool-id: tool-id }) err-not-found))
      )
      (map-set tool-borrow-count
        { tool-id: tool-id }
        { 
          total-borrows: (get total-borrows current-stats),
          total-usage-hours: (+ (get total-usage-hours current-stats) usage-hours)
        }
      )
    )
    
    (var-set active-borrows (- (var-get active-borrows) u1))
    (ok true)
  )
)

(define-public (schedule-maintenance
  (tool-id uint)
  (scheduled-date uint)
  (maintenance-type (string-ascii 64))
  (description (string-ascii 256))
  (estimated-cost uint)
)
  (let
    (
      (new-maintenance-id (+ (var-get maintenance-id-nonce) u1))
    )
    (asserts! (>= scheduled-date stacks-block-height) err-invalid-dates)
    
    (map-set maintenance-schedules
      { maintenance-id: new-maintenance-id }
      {
        tool-id: tool-id,
        scheduled-date: scheduled-date,
        maintenance-type: maintenance-type,
        description: description,
        status: u1,
        completed-at: none,
        performed-by: none,
        cost: estimated-cost
      }
    )
    
    (map-set tool-maintenance-history
      { tool-id: tool-id, maintenance-id: new-maintenance-id }
      { completed: false }
    )
    
    (var-set maintenance-id-nonce new-maintenance-id)
    (ok new-maintenance-id)
  )
)

(define-public (complete-maintenance
  (maintenance-id uint)
  (actual-cost uint)
)
  (let
    (
      (maintenance (unwrap! (map-get? maintenance-schedules { maintenance-id: maintenance-id }) err-not-found))
    )
    (map-set maintenance-schedules
      { maintenance-id: maintenance-id }
      (merge maintenance {
        status: u3,
        completed-at: (some stacks-block-height),
        performed-by: (some tx-sender),
        cost: actual-cost
      })
    )
    
    (map-set tool-maintenance-history
      { tool-id: (get tool-id maintenance), maintenance-id: maintenance-id }
      { completed: true }
    )
    
    (ok true)
  )
)

(define-public (request-repair
  (tool-id uint)
  (issue-description (string-ascii 256))
  (priority uint)
  (estimated-cost uint)
)
  (let
    (
      (new-repair-id (+ (var-get repair-id-nonce) u1))
    )
    (asserts! (<= priority u5) err-invalid-dates)
    
    (map-set repair-requests
      { repair-id: new-repair-id }
      {
        tool-id: tool-id,
        requester: tx-sender,
        issue-description: issue-description,
        priority: priority,
        status: u1,
        requested-at: stacks-block-height,
        approved-at: none,
        completed-at: none,
        estimated-cost: estimated-cost,
        actual-cost: none
      }
    )
    
    (var-set repair-id-nonce new-repair-id)
    (ok new-repair-id)
  )
)

(define-public (approve-repair (repair-id uint))
  (let
    (
      (repair (unwrap! (map-get? repair-requests { repair-id: repair-id }) err-not-found))
    )
    (map-set repair-requests
      { repair-id: repair-id }
      (merge repair {
        status: u2,
        approved-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

(define-public (complete-repair
  (repair-id uint)
  (actual-cost uint)
)
  (let
    (
      (repair (unwrap! (map-get? repair-requests { repair-id: repair-id }) err-not-found))
    )
    (map-set repair-requests
      { repair-id: repair-id }
      (merge repair {
        status: u4,
        completed-at: (some stacks-block-height),
        actual-cost: (some actual-cost)
      })
    )
    (ok true)
  )
)

(define-public (request-replacement
  (tool-id uint)
  (reason (string-ascii 256))
)
  (begin
    (map-set replacement-tracking
      { tool-id: tool-id }
      {
        needs-replacement: true,
        reason: reason,
        requested-at: stacks-block-height,
        approved: false
      }
    )
    (ok true)
  )
)

(define-public (approve-replacement (tool-id uint))
  (let
    (
      (replacement (unwrap! (map-get? replacement-tracking { tool-id: tool-id }) err-not-found))
    )
    (map-set replacement-tracking
      { tool-id: tool-id }
      (merge replacement { approved: true })
    )
    (ok true)
  )
)

;; title: usage-maintenance-tracker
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

