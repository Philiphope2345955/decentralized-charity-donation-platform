;; title: impact-measurement-and-reporting
;; version: 1.0.0
;; summary: Quantifies charitable impact and issues verifiable certificates
;; description: Measures impact across education, health, poverty reduction, and environment
;;              using standardized metrics. Issues certificates and manages recurring donations.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-metric (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-invalid-amount (err u205))
(define-constant err-insufficient-impact (err u206))
(define-constant err-subscription-inactive (err u207))
(define-constant err-beneficiary-not-verified (err u208))

;; Impact category constants
(define-constant category-education u1)
(define-constant category-health u2)
(define-constant category-poverty u3)
(define-constant category-environment u4)

;; Minimum impact score for auto-renewal
(define-constant min-impact-score-for-renewal u70)

;; Data Variables
(define-data-var certificate-counter uint u0)
(define-data-var project-counter uint u0)
(define-data-var subscription-counter uint u0)
(define-data-var beneficiary-counter uint u0)
(define-data-var donor-fund-counter uint u0)
(define-data-var total-impact-score uint u0)

;; Data Maps

;; Impact projects with measurable outcomes
(define-map projects
  { project-id: uint }
  {
    ngo-address: principal,
    project-name: (string-utf8 200),
    category: uint,
    target-beneficiaries: uint,
    actual-beneficiaries: uint,
    start-date: uint,
    end-date: uint,
    total-funding: uint,
    impact-score: uint,
    verified: bool,
    active: bool
  }
)

;; Impact metrics per project
(define-map impact-metrics
  { project-id: uint }
  {
    education-hours: uint,
    health-treatments: uint,
    people-lifted: uint,
    co2-reduced: uint,
    jobs-created: uint,
    meals-provided: uint,
    verified-outcomes: bool
  }
)

;; Impact certificates issued to donors
(define-map certificates
  { certificate-id: uint }
  {
    donor: principal,
    project-id: uint,
    donation-amount: uint,
    impact-contribution: uint,
    issue-date: uint,
    category: uint,
    measurable-outcome: (string-utf8 300),
    certificate-hash: (string-ascii 64)
  }
)

;; Donor certificates mapping
(define-map donor-certificates
  { donor: principal, index: uint }
  { certificate-id: uint }
)

;; Track certificate count per donor
(define-map donor-certificate-count
  { donor: principal }
  { count: uint }
)

;; Recurring donation subscriptions
(define-map subscriptions
  { subscription-id: uint }
  {
    donor: principal,
    project-id: uint,
    amount: uint,
    frequency: uint,
    next-payment-date: uint,
    total-payments: uint,
    active: bool,
    auto-renew: bool,
    min-impact-threshold: uint
  }
)

;; Donor-advised funds with smart contract rules
(define-map donor-advised-funds
  { fund-id: uint }
  {
    donor: principal,
    total-balance: uint,
    allocated: uint,
    category-preference: uint,
    min-impact-requirement: uint,
    beneficiary-criteria: (string-utf8 300),
    created-date: uint,
    active: bool
  }
)

;; Beneficiaries connected to donors
(define-map beneficiaries
  { beneficiary-id: uint }
  {
    project-id: uint,
    name: (string-utf8 100),
    story: (string-utf8 500),
    photo-hash: (string-ascii 64),
    verification-status: bool,
    connected-donors: uint,
    impact-received: uint
  }
)

;; Donor-beneficiary connections
(define-map donor-beneficiary-links
  { donor: principal, beneficiary-id: uint }
  {
    connection-date: uint,
    total-support: uint,
    messages-exchanged: uint
  }
)

;; Impact scoring history
(define-map impact-history
  { project-id: uint, period: uint }
  {
    period-start: uint,
    period-end: uint,
    beneficiaries-served: uint,
    impact-score: uint,
    verified: bool
  }
)

;; Public Functions

;; Register a new impact project
(define-public (register-project 
    (ngo-address principal)
    (project-name (string-utf8 200))
    (category uint)
    (target-beneficiaries uint)
    (start-date uint))
  (let
    (
      (new-project-id (+ (var-get project-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= category category-environment) err-invalid-metric)
    (asserts! (>= category category-education) err-invalid-metric)
    
    (map-set projects
      { project-id: new-project-id }
      {
        ngo-address: ngo-address,
        project-name: project-name,
        category: category,
        target-beneficiaries: target-beneficiaries,
        actual-beneficiaries: u0,
        start-date: start-date,
        end-date: u0,
        total-funding: u0,
        impact-score: u0,
        verified: false,
        active: true
      }
    )
    
    ;; Initialize metrics
    (map-set impact-metrics
      { project-id: new-project-id }
      {
        education-hours: u0,
        health-treatments: u0,
        people-lifted: u0,
        co2-reduced: u0,
        jobs-created: u0,
        meals-provided: u0,
        verified-outcomes: false
      }
    )
    
    (var-set project-counter new-project-id)
    (ok new-project-id)
  )
)

;; Update project impact metrics
(define-public (update-impact-metrics
    (project-id uint)
    (education-hrs uint)
    (health-treatments uint)
    (people-lifted uint)
    (co2-reduced uint)
    (jobs-created uint)
    (meals-provided uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (current-metrics (unwrap! (map-get? impact-metrics { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get ngo-address project)) err-unauthorized)
    (asserts! (get active project) err-not-found)
    
    (map-set impact-metrics
      { project-id: project-id }
      {
        education-hours: education-hrs,
        health-treatments: health-treatments,
        people-lifted: people-lifted,
        co2-reduced: co2-reduced,
        jobs-created: jobs-created,
        meals-provided: meals-provided,
        verified-outcomes: false
      }
    )
    
    (ok true)
  )
)

;; Calculate and set impact score
(define-public (calculate-impact-score (project-id uint) (actual-beneficiaries uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (metrics (unwrap! (map-get? impact-metrics { project-id: project-id }) err-not-found))
      (impact-score (compute-impact-score project metrics actual-beneficiaries))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update project with impact score
    (map-set projects
      { project-id: project-id }
      (merge project {
        actual-beneficiaries: actual-beneficiaries,
        impact-score: impact-score,
        verified: true
      })
    )
    
    ;; Mark metrics as verified
    (map-set impact-metrics
      { project-id: project-id }
      (merge metrics { verified-outcomes: true })
    )
    
    ;; Update total impact
    (var-set total-impact-score (+ (var-get total-impact-score) impact-score))
    
    (ok impact-score)
  )
)

;; Issue impact certificate to donor
(define-public (issue-certificate
    (donor principal)
    (project-id uint)
    (donation-amount uint)
    (measurable-outcome (string-utf8 300))
    (cert-hash (string-ascii 64)))
  (let
    (
      (new-cert-id (+ (var-get certificate-counter) u1))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (donor-cert-count (default-to { count: u0 } (map-get? donor-certificate-count { donor: donor })))
      (impact-contribution (/ (* (get impact-score project) donation-amount) (get total-funding project)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get verified project) err-not-found)
    
    ;; Create certificate
    (map-set certificates
      { certificate-id: new-cert-id }
      {
        donor: donor,
        project-id: project-id,
        donation-amount: donation-amount,
        impact-contribution: impact-contribution,
        issue-date: stacks-block-height,
        category: (get category project),
        measurable-outcome: measurable-outcome,
        certificate-hash: cert-hash
      }
    )
    
    ;; Update donor certificate mapping
    (let
      (
        (new-index (+ (get count donor-cert-count) u1))
      )
      (map-set donor-certificates
        { donor: donor, index: new-index }
        { certificate-id: new-cert-id }
      )
      
      (map-set donor-certificate-count
        { donor: donor }
        { count: new-index }
      )
    )
    
    (var-set certificate-counter new-cert-id)
    (ok new-cert-id)
  )
)

;; Create recurring donation subscription
(define-public (create-subscription
    (project-id uint)
    (amount uint)
    (frequency uint)
    (auto-renew bool)
    (min-impact-threshold uint))
  (let
    (
      (new-sub-id (+ (var-get subscription-counter) u1))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get active project) err-not-found)
    
    (map-set subscriptions
      { subscription-id: new-sub-id }
      {
        donor: tx-sender,
        project-id: project-id,
        amount: amount,
        frequency: frequency,
        next-payment-date: (+ stacks-block-height frequency),
        total-payments: u0,
        active: true,
        auto-renew: auto-renew,
        min-impact-threshold: min-impact-threshold
      }
    )
    
    (var-set subscription-counter new-sub-id)
    (ok new-sub-id)
  )
)

;; Process recurring donation
(define-public (process-recurring-donation (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
      (project (unwrap! (map-get? projects { project-id: (get project-id subscription) }) err-not-found))
    )
    (asserts! (get active subscription) err-subscription-inactive)
    (asserts! (>= stacks-block-height (get next-payment-date subscription)) err-unauthorized)
    
    ;; Check if impact meets threshold for auto-renewal
    (if (get auto-renew subscription)
      (asserts! (>= (get impact-score project) (get min-impact-threshold subscription)) err-insufficient-impact)
      true
    )
    
    ;; Update subscription
    (map-set subscriptions
      { subscription-id: subscription-id }
      (merge subscription {
        next-payment-date: (+ stacks-block-height (get frequency subscription)),
        total-payments: (+ (get total-payments subscription) u1)
      })
    )
    
    (ok true)
  )
)

;; Create donor-advised fund
(define-public (create-donor-advised-fund
    (initial-balance uint)
    (category-preference uint)
    (min-impact uint)
    (criteria (string-utf8 300)))
  (let
    (
      (new-fund-id (+ (var-get donor-fund-counter) u1))
    )
    (asserts! (> initial-balance u0) err-invalid-amount)
    (asserts! (<= category-preference category-environment) err-invalid-metric)
    
    (map-set donor-advised-funds
      { fund-id: new-fund-id }
      {
        donor: tx-sender,
        total-balance: initial-balance,
        allocated: u0,
        category-preference: category-preference,
        min-impact-requirement: min-impact,
        beneficiary-criteria: criteria,
        created-date: stacks-block-height,
        active: true
      }
    )
    
    (var-set donor-fund-counter new-fund-id)
    (ok new-fund-id)
  )
)

;; Register beneficiary for donor connection
(define-public (register-beneficiary
    (project-id uint)
    (name (string-utf8 100))
    (story (string-utf8 500))
    (photo-hash (string-ascii 64)))
  (let
    (
      (new-beneficiary-id (+ (var-get beneficiary-counter) u1))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get ngo-address project)) err-unauthorized)
    
    (map-set beneficiaries
      { beneficiary-id: new-beneficiary-id }
      {
        project-id: project-id,
        name: name,
        story: story,
        photo-hash: photo-hash,
        verification-status: false,
        connected-donors: u0,
        impact-received: u0
      }
    )
    
    (var-set beneficiary-counter new-beneficiary-id)
    (ok new-beneficiary-id)
  )
)

;; Connect donor with beneficiary
(define-public (connect-donor-to-beneficiary (beneficiary-id uint) (support-amount uint))
  (let
    (
      (beneficiary (unwrap! (map-get? beneficiaries { beneficiary-id: beneficiary-id }) err-not-found))
    )
    (asserts! (get verification-status beneficiary) err-beneficiary-not-verified)
    (asserts! (> support-amount u0) err-invalid-amount)
    
    ;; Create connection
    (map-set donor-beneficiary-links
      { donor: tx-sender, beneficiary-id: beneficiary-id }
      {
        connection-date: stacks-block-height,
        total-support: support-amount,
        messages-exchanged: u0
      }
    )
    
    ;; Update beneficiary stats
    (map-set beneficiaries
      { beneficiary-id: beneficiary-id }
      (merge beneficiary {
        connected-donors: (+ (get connected-donors beneficiary) u1),
        impact-received: (+ (get impact-received beneficiary) support-amount)
      })
    )
    
    (ok true)
  )
)

;; Verify beneficiary
(define-public (verify-beneficiary (beneficiary-id uint))
  (let
    (
      (beneficiary (unwrap! (map-get? beneficiaries { beneficiary-id: beneficiary-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set beneficiaries
      { beneficiary-id: beneficiary-id }
      (merge beneficiary { verification-status: true })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get impact metrics
(define-read-only (get-impact-metrics (project-id uint))
  (map-get? impact-metrics { project-id: project-id })
)

;; Get certificate
(define-read-only (get-certificate (certificate-id uint))
  (map-get? certificates { certificate-id: certificate-id })
)

;; Get donor certificate by index
(define-read-only (get-donor-certificate (donor principal) (index uint))
  (map-get? donor-certificates { donor: donor, index: index })
)

;; Get donor certificate count
(define-read-only (get-donor-certificate-count (donor principal))
  (map-get? donor-certificate-count { donor: donor })
)

;; Get subscription
(define-read-only (get-subscription (subscription-id uint))
  (map-get? subscriptions { subscription-id: subscription-id })
)

;; Get donor-advised fund
(define-read-only (get-donor-fund (fund-id uint))
  (map-get? donor-advised-funds { fund-id: fund-id })
)

;; Get beneficiary
(define-read-only (get-beneficiary (beneficiary-id uint))
  (map-get? beneficiaries { beneficiary-id: beneficiary-id })
)

;; Get donor-beneficiary connection
(define-read-only (get-donor-beneficiary-link (donor principal) (beneficiary-id uint))
  (map-get? donor-beneficiary-links { donor: donor, beneficiary-id: beneficiary-id })
)

;; Get platform impact statistics
(define-read-only (get-platform-impact-stats)
  (ok {
    total-projects: (var-get project-counter),
    total-certificates: (var-get certificate-counter),
    total-subscriptions: (var-get subscription-counter),
    total-beneficiaries: (var-get beneficiary-counter),
    total-impact-score: (var-get total-impact-score),
    donor-funds: (var-get donor-fund-counter)
  })
)

;; Private Functions

;; Compute impact score based on metrics and outcomes
(define-private (compute-impact-score (project {ngo-address: principal, project-name: (string-utf8 200), category: uint, target-beneficiaries: uint, actual-beneficiaries: uint, start-date: uint, end-date: uint, total-funding: uint, impact-score: uint, verified: bool, active: bool}) (metrics {education-hours: uint, health-treatments: uint, people-lifted: uint, co2-reduced: uint, jobs-created: uint, meals-provided: uint, verified-outcomes: bool}) (actual-beneficiaries uint))
  (let
    (
      (target (get target-beneficiaries project))
      (achievement-rate (if (> target u0) (/ (* actual-beneficiaries u100) target) u0))
      (category (get category project))
      (category-score (calculate-category-score category metrics))
    )
    ;; Compute weighted score: 60% achievement rate + 40% category-specific metrics
    (/ (+ (* achievement-rate u60) (* category-score u40)) u100)
  )
)

;; Calculate category-specific impact score
(define-private (calculate-category-score (category uint) (metrics {education-hours: uint, health-treatments: uint, people-lifted: uint, co2-reduced: uint, jobs-created: uint, meals-provided: uint, verified-outcomes: bool}))
  (if (is-eq category category-education)
    (if (> (get education-hours metrics) u0) u100 u0)
    (if (is-eq category category-health)
      (if (> (get health-treatments metrics) u0) u100 u0)
      (if (is-eq category category-poverty)
        (if (> (get people-lifted metrics) u0) u100 u0)
        (if (is-eq category category-environment)
          (if (> (get co2-reduced metrics) u0) u100 u0)
          u0
        )
      )
    )
  )
)

