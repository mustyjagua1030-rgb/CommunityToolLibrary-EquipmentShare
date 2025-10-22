;; Tool Inventory Registry Contract
;; Manages tool catalog with condition ratings, availability, and safety certifications

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-condition (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-not-available (err u105))

;; Data Variables
(define-data-var tool-id-nonce uint u0)
(define-data-var total-tools uint u0)
(define-data-var total-available uint u0)

;; Tool condition ratings: 1=Poor, 2=Fair, 3=Good, 4=VeryGood, 5=Excellent
;; Tool status: true=available, false=unavailable

;; Data Maps
(define-map tools
  { tool-id: uint }
  {
    owner: principal,
    tool-name: (string-ascii 64),
    tool-type: (string-ascii 32),
    description: (string-ascii 256),
    condition-rating: uint,
    is-available: bool,
    requires-certification: bool,
    safety-level: uint,
    created-at: uint,
    last-updated: uint
  }
)

(define-map tool-certifications
  { tool-id: uint }
  { 
    certification-name: (string-ascii 64),
    certification-level: uint,
    is-required: bool
  }
)

(define-map user-tools
  { owner: principal, tool-id: uint }
  { registered: bool }
)

(define-map tool-availability-log
  { tool-id: uint, timestamp: uint }
  { 
    previous-status: bool,
    new-status: bool,
    changed-by: principal
  }
)

;; Read-only functions
(define-read-only (get-tool (tool-id uint))
  (map-get? tools { tool-id: tool-id })
)

(define-read-only (get-tool-certification (tool-id uint))
  (map-get? tool-certifications { tool-id: tool-id })
)

(define-read-only (get-total-tools)
  (ok (var-get total-tools))
)

(define-read-only (get-total-available)
  (ok (var-get total-available))
)

(define-read-only (is-tool-available (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool (ok (get is-available tool))
    err-not-found
  )
)

(define-read-only (get-tool-owner (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool (ok (get owner tool))
    err-not-found
  )
)

(define-read-only (check-user-owns-tool (owner principal) (tool-id uint))
  (ok (default-to false (get registered (map-get? user-tools { owner: owner, tool-id: tool-id }))))
)

(define-read-only (get-tool-condition (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool (ok (get condition-rating tool))
    err-not-found
  )
)

(define-read-only (requires-certification (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool (ok (get requires-certification tool))
    err-not-found
  )
)

;; Public functions
(define-public (register-tool 
  (tool-name (string-ascii 64))
  (tool-type (string-ascii 32))
  (description (string-ascii 256))
  (condition-rating uint)
  (requires-cert bool)
  (safety-level uint)
)
  (let
    (
      (new-tool-id (+ (var-get tool-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (<= condition-rating u5) err-invalid-condition)
    (asserts! (>= condition-rating u1) err-invalid-condition)
    (asserts! (<= safety-level u5) err-invalid-condition)
    
    (map-set tools
      { tool-id: new-tool-id }
      {
        owner: tx-sender,
        tool-name: tool-name,
        tool-type: tool-type,
        description: description,
        condition-rating: condition-rating,
        is-available: true,
        requires-certification: requires-cert,
        safety-level: safety-level,
        created-at: current-block,
        last-updated: current-block
      }
    )
    
    (map-set user-tools
      { owner: tx-sender, tool-id: new-tool-id }
      { registered: true }
    )
    
    (var-set tool-id-nonce new-tool-id)
    (var-set total-tools (+ (var-get total-tools) u1))
    (var-set total-available (+ (var-get total-available) u1))
    
    (ok new-tool-id)
  )
)

(define-public (update-tool-condition (tool-id uint) (new-condition uint))
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    (asserts! (<= new-condition u5) err-invalid-condition)
    (asserts! (>= new-condition u1) err-invalid-condition)
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { 
        condition-rating: new-condition,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (set-tool-availability (tool-id uint) (available bool))
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
      (old-status (get is-available tool))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { 
        is-available: available,
        last-updated: stacks-block-height
      })
    )
    
    (map-set tool-availability-log
      { tool-id: tool-id, timestamp: stacks-block-height }
      {
        previous-status: old-status,
        new-status: available,
        changed-by: tx-sender
      }
    )
    
    (if (and old-status (not available))
      (var-set total-available (- (var-get total-available) u1))
      (if (and (not old-status) available)
        (var-set total-available (+ (var-get total-available) u1))
        true
      )
    )
    
    (ok true)
  )
)

(define-public (add-tool-certification 
  (tool-id uint)
  (cert-name (string-ascii 64))
  (cert-level uint)
)
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    (asserts! (get requires-certification tool) err-invalid-condition)
    
    (map-set tool-certifications
      { tool-id: tool-id }
      {
        certification-name: cert-name,
        certification-level: cert-level,
        is-required: true
      }
    )
    (ok true)
  )
)

(define-public (update-tool-description (tool-id uint) (new-description (string-ascii 256)))
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { 
        description: new-description,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (transfer-tool-ownership (tool-id uint) (new-owner principal))
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-delete user-tools { owner: tx-sender, tool-id: tool-id })
    
    (map-set user-tools
      { owner: new-owner, tool-id: tool-id }
      { registered: true }
    )
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { 
        owner: new-owner,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; title: tool-inventory-registry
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

