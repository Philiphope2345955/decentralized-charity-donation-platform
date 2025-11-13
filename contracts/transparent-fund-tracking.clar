;; title: transparent-fund-tracking
;; version: 1.0.0
;; summary: Transparent donation tracking system with complete fund flow visibility
;; description: Records every donation and tracks fund flow from donor to final beneficiary
;;              with GPS verification, photo proof, and real-time spending reports.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-amount (err u101))
(define-constant err-donation-not-found (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-already-disbursed (err u104))
(define-constant err-not-disbursed (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-ngo-not-registered (err u107))
(define-constant err-already-verified (err u108))

;; Status constants
(define-constant status-pending u0)
(define-constant status-disbursed u1)
(define-constant status-verified u2)
(define-constant status-completed u3)
(define-constant status-refunded u4)

;; Data Variables
(define-data-var donation-counter uint u0)
(define-data-var ngo-counter uint u0)
(define-data-var platform-fee-percentage uint u3) ;; 3% platform fee
(define-data-var total-donations-received uint u0)
(define-data-var total-funds-disbursed uint u0)

;; Data Maps

;; Registered NGOs
(define-map ngos
  { ngo-id: uint }
  {
    ngo-address: principal,
    name: (string-ascii 100),
    registration-date: uint,
    total-received: uint,
    verified: bool,
    active: bool
  }
)

;; NGO address to ID mapping
(define-map ngo-address-to-id
  { ngo-address: principal }
  { ngo-id: uint }
)

;; Donation records
(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    amount: uint,
    ngo-id: uint,
    purpose: (string-utf8 500),
    donation-date: uint,
    disbursement-date: uint,
    status: uint,
    net-amount: uint,
    platform-fee: uint
  }
)

;; Fund disbursement tracking
(define-map disbursements
  { donation-id: uint }
  {
    ngo-address: principal,
    amount-disbursed: uint,
    disbursement-timestamp: uint,
    spending-report: (string-utf8 500),
    gps-coordinates: (string-ascii 100),
    photo-hash: (string-ascii 64),
    verified: bool
  }
)

;; Audit trail for complete transparency
(define-map audit-trail
  { donation-id: uint, event-id: uint }
  {
    event-type: (string-ascii 50),
    timestamp: uint,
    actor: principal,
    details: (string-utf8 300)
  }
)

;; Track audit event count per donation
(define-map audit-event-counter
  { donation-id: uint }
  { count: uint }
)

;; Donor donation history
(define-map donor-stats
  { donor: principal }
  {
    total-donated: uint,
    donation-count: uint,
    first-donation-date: uint
  }
)

;; Public Functions

;; Register a new NGO
(define-public (register-ngo (ngo-address principal) (name (string-ascii 100)))
  (let
    (
      (new-ngo-id (+ (var-get ngo-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? ngo-address-to-id { ngo-address: ngo-address })) err-unauthorized)
    
    (map-set ngos
      { ngo-id: new-ngo-id }
      {
        ngo-address: ngo-address,
        name: name,
        registration-date: current-block,
        total-received: u0,
        verified: true,
        active: true
      }
    )
    
    (map-set ngo-address-to-id
      { ngo-address: ngo-address }
      { ngo-id: new-ngo-id }
    )
    
    (var-set ngo-counter new-ngo-id)
    (ok new-ngo-id)
  )
)

;; Make a donation
(define-public (make-donation (ngo-id uint) (purpose (string-utf8 500)))
  (let
    (
      (donation-amount (stx-get-balance tx-sender))
      (new-donation-id (+ (var-get donation-counter) u1))
      (platform-fee (/ (* donation-amount (var-get platform-fee-percentage)) u100))
      (net-amount (- donation-amount platform-fee))
      (current-block stacks-block-height)
      (ngo-data (unwrap! (map-get? ngos { ngo-id: ngo-id }) err-ngo-not-registered))
    )
    (asserts! (> donation-amount u0) err-invalid-amount)
    (asserts! (get active ngo-data) err-ngo-not-registered)
    
    ;; Record donation
    (map-set donations
      { donation-id: new-donation-id }
      {
        donor: tx-sender,
        amount: donation-amount,
        ngo-id: ngo-id,
        purpose: purpose,
        donation-date: current-block,
        disbursement-date: u0,
        status: status-pending,
        net-amount: net-amount,
        platform-fee: platform-fee
      }
    )
    
    ;; Update donor stats
    (update-donor-stats tx-sender donation-amount current-block)
    
    ;; Create audit trail
    (add-audit-event new-donation-id "donation-received" tx-sender u"Donation received from donor")
    
    ;; Update totals
    (var-set donation-counter new-donation-id)
    (var-set total-donations-received (+ (var-get total-donations-received) donation-amount))
    
    (ok new-donation-id)
  )
)

;; Disburse funds to NGO
(define-public (disburse-to-ngo (donation-id uint))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
      (ngo-data (unwrap! (map-get? ngos { ngo-id: (get ngo-id donation) }) err-ngo-not-registered))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status donation) status-pending) err-already-disbursed)
    
    ;; Update donation status
    (map-set donations
      { donation-id: donation-id }
      (merge donation { 
        status: status-disbursed,
        disbursement-date: current-block
      })
    )
    
    ;; Record disbursement
    (map-set disbursements
      { donation-id: donation-id }
      {
        ngo-address: (get ngo-address ngo-data),
        amount-disbursed: (get net-amount donation),
        disbursement-timestamp: current-block,
        spending-report: u"",
        gps-coordinates: "",
        photo-hash: "",
        verified: false
      }
    )
    
    ;; Update NGO stats
    (map-set ngos
      { ngo-id: (get ngo-id donation) }
      (merge ngo-data {
        total-received: (+ (get total-received ngo-data) (get net-amount donation))
      })
    )
    
    ;; Add audit event
    (add-audit-event donation-id "funds-disbursed" contract-owner u"Funds disbursed to NGO")
    
    ;; Update totals
    (var-set total-funds-disbursed (+ (var-get total-funds-disbursed) (get net-amount donation)))
    
    (ok true)
  )
)

;; Submit project verification (GPS + photo)
(define-public (submit-verification 
    (donation-id uint) 
    (spending-report (string-utf8 500))
    (gps-coords (string-ascii 100))
    (photo-hash (string-ascii 64)))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
      (disbursement (unwrap! (map-get? disbursements { donation-id: donation-id }) err-not-disbursed))
      (ngo-id-data (unwrap! (map-get? ngo-address-to-id { ngo-address: tx-sender }) err-unauthorized))
    )
    (asserts! (is-eq (get ngo-id donation) (get ngo-id ngo-id-data)) err-unauthorized)
    (asserts! (is-eq (get status donation) status-disbursed) err-invalid-status)
    (asserts! (not (get verified disbursement)) err-already-verified)
    
    ;; Update disbursement with verification data
    (map-set disbursements
      { donation-id: donation-id }
      (merge disbursement {
        spending-report: spending-report,
        gps-coordinates: gps-coords,
        photo-hash: photo-hash,
        verified: true
      })
    )
    
    ;; Update donation status
    (map-set donations
      { donation-id: donation-id }
      (merge donation { status: status-verified })
    )
    
    ;; Add audit event
    (add-audit-event donation-id "verification-submitted" tx-sender u"Project verification submitted with GPS and photo proof")
    
    (ok true)
  )
)

;; Confirm project completion
(define-public (confirm-completion (donation-id uint))
  (let
    (
      (donation (unwrap! (map-get? donations { donation-id: donation-id }) err-donation-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status donation) status-verified) err-invalid-status)
    
    ;; Update to completed status
    (map-set donations
      { donation-id: donation-id }
      (merge donation { status: status-completed })
    )
    
    ;; Add audit event
    (add-audit-event donation-id "project-completed" contract-owner u"Project verified and marked as completed")
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get donation details
(define-read-only (get-donation (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

;; Get disbursement details
(define-read-only (get-disbursement (donation-id uint))
  (map-get? disbursements { donation-id: donation-id })
)

;; Get NGO details
(define-read-only (get-ngo (ngo-id uint))
  (map-get? ngos { ngo-id: ngo-id })
)

;; Get audit event
(define-read-only (get-audit-event (donation-id uint) (event-id uint))
  (map-get? audit-trail { donation-id: donation-id, event-id: event-id })
)

;; Get donor statistics
(define-read-only (get-donor-stats (donor principal))
  (map-get? donor-stats { donor: donor })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-donations: (var-get total-donations-received),
    total-disbursed: (var-get total-funds-disbursed),
    total-ngos: (var-get ngo-counter),
    donation-count: (var-get donation-counter),
    platform-fee: (var-get platform-fee-percentage)
  })
)

;; Get NGO ID by address
(define-read-only (get-ngo-id-by-address (ngo-address principal))
  (map-get? ngo-address-to-id { ngo-address: ngo-address })
)

;; Private Functions

;; Update donor statistics
(define-private (update-donor-stats (donor principal) (amount uint) (timestamp uint))
  (match (map-get? donor-stats { donor: donor })
    existing-stats
      (map-set donor-stats
        { donor: donor }
        {
          total-donated: (+ (get total-donated existing-stats) amount),
          donation-count: (+ (get donation-count existing-stats) u1),
          first-donation-date: (get first-donation-date existing-stats)
        }
      )
    (map-set donor-stats
      { donor: donor }
      {
        total-donated: amount,
        donation-count: u1,
        first-donation-date: timestamp
      }
    )
  )
)

;; Add audit trail event
(define-private (add-audit-event (donation-id uint) (event-type (string-ascii 50)) (actor principal) (details (string-utf8 300)))
  (let
    (
      (current-count (default-to { count: u0 } (map-get? audit-event-counter { donation-id: donation-id })))
      (new-event-id (+ (get count current-count) u1))
    )
    (map-set audit-trail
      { donation-id: donation-id, event-id: new-event-id }
      {
        event-type: event-type,
        timestamp: stacks-block-height,
        actor: actor,
        details: details
      }
    )
    
    (map-set audit-event-counter
      { donation-id: donation-id }
      { count: new-event-id }
    )
    true
  )
)

