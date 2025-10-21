;; Consent Manager Smart Contract
;; Manages user consent for data processing activities

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u3001))
(define-constant ERR-INVALID-USER (err u3002))
(define-constant ERR-CONSENT-NOT-FOUND (err u3003))
(define-constant ERR-INVALID-PURPOSE (err u3004))
(define-constant ERR-CONSENT-EXPIRED (err u3005))
(define-constant ERR-ALREADY-CONSENTED (err u3006))
(define-constant ERR-INVALID-REQUEST (err u3007))
(define-constant ERR-DATA-NOT-FOUND (err u3008))

;; Consent Status
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-WITHDRAWN "withdrawn")
(define-constant STATUS-EXPIRED "expired")

;; Processing Purposes
(define-constant PURPOSE-MARKETING "marketing")
(define-constant PURPOSE-ANALYTICS "analytics")
(define-constant PURPOSE-FUNCTIONAL "functional")
(define-constant PURPOSE-PERSONALIZATION "personalization")

;; Data Variables
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var consent-counter uint u0)
(define-data-var request-counter uint u0)
(define-data-var total-users uint u0)

;; Data Maps
(define-map users
  { user-id: principal }
  {
    email: (string-ascii 100),
    full-name: (string-ascii 100),
    country: (string-ascii 50),
    registration-date: uint,
    is-active: bool,
    gdpr-applicable: bool
  }
)

(define-map processing-purposes
  { purpose-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    legal-basis: (string-ascii 50),
    retention-period: uint,
    is-active: bool
  }
)

(define-map user-consents
  { consent-id: uint }
  {
    user-id: principal,
    purpose-id: uint,
    consent-given: bool,
    consent-date: uint,
    expiry-date: (optional uint),
    status: (string-ascii 20),
    withdrawal-date: (optional uint),
    ip-address: (string-ascii 45),
    user-agent: (string-ascii 200)
  }
)

(define-map data-subject-requests
  { request-id: uint }
  {
    user-id: principal,
    request-type: (string-ascii 20),
    status: (string-ascii 20),
    submitted-date: uint,
    processed-date: (optional uint),
    processor: (optional principal),
    description: (string-ascii 300)
  }
)

(define-map user-data-inventory
  { user-id: principal, data-category: (string-ascii 30) }
  {
    data-type: (string-ascii 50),
    collection-date: uint,
    last-updated: uint,
    retention-period: uint,
    processing-purposes: (list 10 uint),
    is-sensitive: bool
  }
)

(define-map consent-audit-log
  { log-id: uint }
  {
    user-id: principal,
    action: (string-ascii 50),
    timestamp: uint,
    details: (string-ascii 200),
    ip-address: (string-ascii 45)
  }
)

(define-map compliance-reports
  { report-id: uint }
  {
    report-type: (string-ascii 30),
    period-start: uint,
    period-end: uint,
    generated-date: uint,
    total-users: uint,
    active-consents: uint,
    withdrawn-consents: uint,
    data-requests: uint
  }
)

;; Public Functions

;; Register user
(define-public (register-user
    (user-id principal)
    (email (string-ascii 100))
    (full-name (string-ascii 100))
    (country (string-ascii 50))
    (gdpr-applicable bool)
  )
  (begin
    (map-set users
      { user-id: user-id }
      {
        email: email,
        full-name: full-name,
        country: country,
        registration-date: stacks-block-height,
        is-active: true,
        gdpr-applicable: gdpr-applicable
      }
    )
    (var-set total-users (+ (var-get total-users) u1))
    (ok user-id)
  )
)

;; Add processing purpose
(define-public (add-processing-purpose
    (purpose-id uint)
    (name (string-ascii 50))
    (description (string-ascii 200))
    (legal-basis (string-ascii 50))
    (retention-period uint)
  )
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (> purpose-id u0) ERR-INVALID-PURPOSE)
    (map-set processing-purposes
      { purpose-id: purpose-id }
      {
        name: name,
        description: description,
        legal-basis: legal-basis,
        retention-period: retention-period,
        is-active: true
      }
    )
    (ok purpose-id)
  )
)

;; Give consent
(define-public (give-consent
    (user-id principal)
    (purpose-id uint)
    (expiry-date (optional uint))
    (ip-address (string-ascii 45))
    (user-agent (string-ascii 200))
  )
  (let
    (
      (consent-id (+ (var-get consent-counter) u1))
      (log-id (+ consent-id u1000))
    )
    (asserts! (is-some (map-get? users { user-id: user-id })) ERR-INVALID-USER)
    (asserts! (is-some (map-get? processing-purposes { purpose-id: purpose-id })) ERR-INVALID-PURPOSE)
    
    ;; Record consent
    (map-set user-consents
      { consent-id: consent-id }
      {
        user-id: user-id,
        purpose-id: purpose-id,
        consent-given: true,
        consent-date: stacks-block-height,
        expiry-date: expiry-date,
        status: STATUS-ACTIVE,
        withdrawal-date: none,
        ip-address: ip-address,
        user-agent: user-agent
      }
    )
    
    ;; Log action
    (map-set consent-audit-log
      { log-id: log-id }
      {
        user-id: user-id,
        action: "CONSENT_GIVEN",
        timestamp: stacks-block-height,
        details: "User gave consent for data processing",
        ip-address: ip-address
      }
    )
    
    (var-set consent-counter consent-id)
    (ok consent-id)
  )
)

;; Withdraw consent
(define-public (withdraw-consent
    (consent-id uint)
    (ip-address (string-ascii 45))
  )
  (let
    (
      (consent (unwrap! (map-get? user-consents { consent-id: consent-id }) ERR-CONSENT-NOT-FOUND))
      (user-id (get user-id consent))
      (log-id (+ consent-id u2000))
    )
    (asserts! (is-eq tx-sender user-id) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status consent) STATUS-ACTIVE) ERR-INVALID-REQUEST)
    
    ;; Update consent status
    (map-set user-consents
      { consent-id: consent-id }
      (merge consent {
        status: STATUS-WITHDRAWN,
        withdrawal-date: (some stacks-block-height)
      })
    )
    
    ;; Log withdrawal
    (map-set consent-audit-log
      { log-id: log-id }
      {
        user-id: user-id,
        action: "CONSENT_WITHDRAWN",
        timestamp: stacks-block-height,
        details: "User withdrew consent for data processing",
        ip-address: ip-address
      }
    )
    
    (ok true)
  )
)

;; Submit data subject request
(define-public (submit-data-request
    (request-type (string-ascii 20))
    (description (string-ascii 300))
  )
  (let
    (
      (request-id (+ (var-get request-counter) u1))
      (user-id tx-sender)
    )
    (asserts! (is-some (map-get? users { user-id: user-id })) ERR-INVALID-USER)
    
    (map-set data-subject-requests
      { request-id: request-id }
      {
        user-id: user-id,
        request-type: request-type,
        status: "submitted",
        submitted-date: stacks-block-height,
        processed-date: none,
        processor: none,
        description: description
      }
    )
    
    (var-set request-counter request-id)
    (ok request-id)
  )
)

;; Process data subject request
(define-public (process-data-request
    (request-id uint)
    (status (string-ascii 20))
  )
  (let
    (
      (request (unwrap! (map-get? data-subject-requests { request-id: request-id }) ERR-INVALID-REQUEST))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    (map-set data-subject-requests
      { request-id: request-id }
      (merge request {
        status: status,
        processed-date: (some stacks-block-height),
        processor: (some tx-sender)
      })
    )
    
    (ok true)
  )
)

;; Record data inventory
(define-public (record-data-inventory
    (user-id principal)
    (data-category (string-ascii 30))
    (data-type (string-ascii 50))
    (retention-period uint)
    (purpose-list (list 10 uint))
    (is-sensitive bool)
  )
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (is-some (map-get? users { user-id: user-id })) ERR-INVALID-USER)
    
    (map-set user-data-inventory
      { user-id: user-id, data-category: data-category }
      {
        data-type: data-type,
        collection-date: stacks-block-height,
        last-updated: stacks-block-height,
        retention-period: retention-period,
        processing-purposes: purpose-list,
        is-sensitive: is-sensitive
      }
    )
    
    (ok true)
  )
)

;; Generate compliance report
(define-public (generate-compliance-report
    (report-type (string-ascii 30))
    (period-start uint)
    (period-end uint)
  )
  (let
    (
      (report-id (+ (var-get request-counter) u5000))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    (map-set compliance-reports
      { report-id: report-id }
      {
        report-type: report-type,
        period-start: period-start,
        period-end: period-end,
        generated-date: stacks-block-height,
        total-users: (var-get total-users),
        active-consents: u0,  ;; Would be calculated from actual data
        withdrawn-consents: u0,  ;; Would be calculated from actual data
        data-requests: (var-get request-counter)
      }
    )
    
    (ok report-id)
  )
)

;; Set contract admin
(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Read-only functions

;; Get user information
(define-read-only (get-user (user-id principal))
  (map-get? users { user-id: user-id })
)

;; Get processing purpose
(define-read-only (get-processing-purpose (purpose-id uint))
  (map-get? processing-purposes { purpose-id: purpose-id })
)

;; Get consent
(define-read-only (get-consent (consent-id uint))
  (map-get? user-consents { consent-id: consent-id })
)

;; Get data subject request
(define-read-only (get-data-request (request-id uint))
  (map-get? data-subject-requests { request-id: request-id })
)

;; Get user data inventory
(define-read-only (get-user-data (user-id principal) (data-category (string-ascii 30)))
  (map-get? user-data-inventory { user-id: user-id, data-category: data-category })
)

;; Get audit log entry
(define-read-only (get-audit-log (log-id uint))
  (map-get? consent-audit-log { log-id: log-id })
)

;; Get compliance report
(define-read-only (get-compliance-report (report-id uint))
  (map-get? compliance-reports { report-id: report-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-users: (var-get total-users),
    consent-counter: (var-get consent-counter),
    request-counter: (var-get request-counter),
    contract-admin: (var-get contract-admin)
  }
)

;; Check if user has active consent for purpose
(define-read-only (has-active-consent (user-id principal) (purpose-id uint))
  ;; This would iterate through consents in a real implementation
  ;; Simplified for demonstration
  (ok true)
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (var-get contract-admin)
)

;; title: consent-manager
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

