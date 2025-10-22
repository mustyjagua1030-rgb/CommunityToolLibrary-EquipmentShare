;; Safety Training System Contract
;; Manages user certifications, workshops, and safety compliance tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-already-certified (err u303))
(define-constant err-not-certified (err u304))
(define-constant err-invalid-level (err u305))
(define-constant err-workshop-full (err u306))

;; Certification levels: 1=Basic, 2=Intermediate, 3=Advanced, 4=Expert, 5=Master
;; Workshop status: 1=Scheduled, 2=InProgress, 3=Completed, 4=Cancelled

;; Data Variables
(define-data-var certification-id-nonce uint u0)
(define-data-var workshop-id-nonce uint u0)
(define-data-var total-certifications uint u0)
(define-data-var total-workshops uint u0)
(define-data-var accident-count uint u0)

;; Data Maps
(define-map user-certifications
  { user: principal, cert-type: (string-ascii 64) }
  {
    certification-id: uint,
    level: uint,
    issued-at: uint,
    expires-at: uint,
    is-valid: bool,
    issuer: principal
  }
)

(define-map certification-requirements
  { tool-type: (string-ascii 64) }
  {
    required-cert-type: (string-ascii 64),
    minimum-level: uint,
    description: (string-ascii 256)
  }
)

(define-map workshops
  { workshop-id: uint }
  {
    title: (string-ascii 128),
    instructor: principal,
    cert-type: (string-ascii 64),
    cert-level: uint,
    scheduled-date: uint,
    max-participants: uint,
    current-participants: uint,
    status: uint,
    location: (string-ascii 128),
    duration-hours: uint
  }
)

(define-map workshop-participants
  { workshop-id: uint, participant: principal }
  { 
    registered-at: uint,
    attended: bool,
    completed: bool,
    certificate-issued: bool
  }
)

(define-map user-workshop-history
  { user: principal, workshop-id: uint }
  { attended: bool, completion-date: (optional uint) }
)

(define-map safety-incidents
  { incident-id: uint }
  {
    reporter: principal,
    tool-id: uint,
    incident-date: uint,
    severity: uint,
    description: (string-ascii 256),
    injuries: bool,
    corrective-action: (string-ascii 256)
  }
)

(define-map user-safety-record
  { user: principal }
  {
    total-incidents: uint,
    safety-score: uint,
    last-incident-date: (optional uint),
    warnings-issued: uint
  }
)

(define-map accident-prevention-metrics
  { tool-type: (string-ascii 64) }
  {
    total-incidents: uint,
    incidents-prevented: uint,
    safety-rating: uint
  }
)

;; Read-only functions
(define-read-only (get-user-certification (user principal) (cert-type (string-ascii 64)))
  (map-get? user-certifications { user: user, cert-type: cert-type })
)

(define-read-only (is-user-certified (user principal) (cert-type (string-ascii 64)))
  (match (map-get? user-certifications { user: user, cert-type: cert-type })
    cert (ok (and (get is-valid cert) (> (get expires-at cert) stacks-block-height)))
    (ok false)
  )
)

(define-read-only (get-certification-requirement (tool-type (string-ascii 64)))
  (map-get? certification-requirements { tool-type: tool-type })
)

(define-read-only (get-workshop (workshop-id uint))
  (map-get? workshops { workshop-id: workshop-id })
)

(define-read-only (get-workshop-participation (workshop-id uint) (participant principal))
  (map-get? workshop-participants { workshop-id: workshop-id, participant: participant })
)

(define-read-only (get-user-safety-record (user principal))
  (map-get? user-safety-record { user: user })
)

(define-read-only (get-total-certifications)
  (ok (var-get total-certifications))
)

(define-read-only (get-total-workshops)
  (ok (var-get total-workshops))
)

(define-read-only (get-accident-count)
  (ok (var-get accident-count))
)

(define-read-only (check-certification-level (user principal) (cert-type (string-ascii 64)) (required-level uint))
  (match (map-get? user-certifications { user: user, cert-type: cert-type })
    cert (ok (and (get is-valid cert) (>= (get level cert) required-level)))
    (ok false)
  )
)

;; Public functions
(define-public (issue-certification
  (user principal)
  (cert-type (string-ascii 64))
  (level uint)
  (validity-blocks uint)
)
  (let
    (
      (new-cert-id (+ (var-get certification-id-nonce) u1))
      (expires-at (+ stacks-block-height validity-blocks))
    )
    (asserts! (<= level u5) err-invalid-level)
    (asserts! (>= level u1) err-invalid-level)
    
    (asserts!
      (match (map-get? user-certifications { user: user, cert-type: cert-type })
        existing-cert (not (get is-valid existing-cert))
        true
      )
      err-already-certified
    )
    
    (map-set user-certifications
      { user: user, cert-type: cert-type }
      {
        certification-id: new-cert-id,
        level: level,
        issued-at: stacks-block-height,
        expires-at: expires-at,
        is-valid: true,
        issuer: tx-sender
      }
    )
    
    (var-set certification-id-nonce new-cert-id)
    (var-set total-certifications (+ (var-get total-certifications) u1))
    
    (ok new-cert-id)
  )
)

(define-public (revoke-certification (user principal) (cert-type (string-ascii 64)))
  (let
    (
      (cert (unwrap! (map-get? user-certifications { user: user, cert-type: cert-type }) err-not-found))
    )
    (map-set user-certifications
      { user: user, cert-type: cert-type }
      (merge cert { is-valid: false })
    )
    (ok true)
  )
)

(define-public (renew-certification
  (cert-type (string-ascii 64))
  (validity-blocks uint)
)
  (let
    (
      (cert (unwrap! (map-get? user-certifications { user: tx-sender, cert-type: cert-type }) err-not-found))
      (new-expiry (+ stacks-block-height validity-blocks))
    )
    (map-set user-certifications
      { user: tx-sender, cert-type: cert-type }
      (merge cert { 
        expires-at: new-expiry,
        is-valid: true
      })
    )
    (ok true)
  )
)

(define-public (set-certification-requirement
  (tool-type (string-ascii 64))
  (required-cert-type (string-ascii 64))
  (minimum-level uint)
  (description (string-ascii 256))
)
  (begin
    (asserts! (<= minimum-level u5) err-invalid-level)
    (map-set certification-requirements
      { tool-type: tool-type }
      {
        required-cert-type: required-cert-type,
        minimum-level: minimum-level,
        description: description
      }
    )
    (ok true)
  )
)

(define-public (create-workshop
  (title (string-ascii 128))
  (cert-type (string-ascii 64))
  (cert-level uint)
  (scheduled-date uint)
  (max-participants uint)
  (location (string-ascii 128))
  (duration-hours uint)
)
  (let
    (
      (new-workshop-id (+ (var-get workshop-id-nonce) u1))
    )
    (asserts! (<= cert-level u5) err-invalid-level)
    (asserts! (> scheduled-date stacks-block-height) err-invalid-level)
    
    (map-set workshops
      { workshop-id: new-workshop-id }
      {
        title: title,
        instructor: tx-sender,
        cert-type: cert-type,
        cert-level: cert-level,
        scheduled-date: scheduled-date,
        max-participants: max-participants,
        current-participants: u0,
        status: u1,
        location: location,
        duration-hours: duration-hours
      }
    )
    
    (var-set workshop-id-nonce new-workshop-id)
    (var-set total-workshops (+ (var-get total-workshops) u1))
    (ok new-workshop-id)
  )
)

(define-public (register-for-workshop (workshop-id uint))
  (let
    (
      (workshop (unwrap! (map-get? workshops { workshop-id: workshop-id }) err-not-found))
    )
    (asserts! (< (get current-participants workshop) (get max-participants workshop)) err-workshop-full)
    
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: tx-sender }
      {
        registered-at: stacks-block-height,
        attended: false,
        completed: false,
        certificate-issued: false
      }
    )
    
    (map-set user-workshop-history
      { user: tx-sender, workshop-id: workshop-id }
      { attended: false, completion-date: none }
    )
    
    (map-set workshops
      { workshop-id: workshop-id }
      (merge workshop { current-participants: (+ (get current-participants workshop) u1) })
    )
    
    (ok true)
  )
)

(define-public (mark-workshop-attendance (workshop-id uint) (participant principal))
  (let
    (
      (participation (unwrap! (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }) err-not-found))
    )
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: participant }
      (merge participation { attended: true })
    )
    
    (map-set user-workshop-history
      { user: participant, workshop-id: workshop-id }
      { attended: true, completion-date: none }
    )
    (ok true)
  )
)

(define-public (complete-workshop (workshop-id uint) (participant principal))
  (let
    (
      (participation (unwrap! (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }) err-not-found))
      (workshop (unwrap! (map-get? workshops { workshop-id: workshop-id }) err-not-found))
    )
    (asserts! (get attended participation) err-unauthorized)
    
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: participant }
      (merge participation { 
        completed: true,
        certificate-issued: true
      })
    )
    
    (map-set user-workshop-history
      { user: participant, workshop-id: workshop-id }
      { attended: true, completion-date: (some stacks-block-height) }
    )
    
    (asserts! (is-ok (issue-certification 
      participant 
      (get cert-type workshop) 
      (get cert-level workshop) 
      u52560)) err-not-found)
    (ok true)
  )
)

(define-public (report-safety-incident
  (tool-id uint)
  (severity uint)
  (description (string-ascii 256))
  (injuries bool)
  (corrective-action (string-ascii 256))
)
  (let
    (
      (incident-id (var-get accident-count))
    )
    (asserts! (<= severity u5) err-invalid-level)
    
    (map-set safety-incidents
      { incident-id: (+ incident-id u1) }
      {
        reporter: tx-sender,
        tool-id: tool-id,
        incident-date: stacks-block-height,
        severity: severity,
        description: description,
        injuries: injuries,
        corrective-action: corrective-action
      }
    )
    
    (let
      (
        (user-record (default-to 
          { total-incidents: u0, safety-score: u100, last-incident-date: none, warnings-issued: u0 }
          (map-get? user-safety-record { user: tx-sender })))
      )
      (map-set user-safety-record
        { user: tx-sender }
        {
          total-incidents: (+ (get total-incidents user-record) u1),
          safety-score: (if (>= (get safety-score user-record) u10) 
                           (- (get safety-score user-record) u10) 
                           u0),
          last-incident-date: (some stacks-block-height),
          warnings-issued: (get warnings-issued user-record)
        }
      )
    )
    
    (var-set accident-count (+ incident-id u1))
    (ok true)
  )
)

(define-public (update-safety-rating (user principal) (new-score uint))
  (let
    (
      (record (default-to 
        { total-incidents: u0, safety-score: u100, last-incident-date: none, warnings-issued: u0 }
        (map-get? user-safety-record { user: user })))
    )
    (asserts! (<= new-score u100) err-invalid-level)
    (map-set user-safety-record
      { user: user }
      (merge record { safety-score: new-score })
    )
    (ok true)
  )
)

;; title: safety-training-system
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

