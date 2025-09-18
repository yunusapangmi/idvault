;; IdVault Credential Manager Contract
;; Manages credentials, certifications, and verifications
;; Handles credential issuance, verification, and trust scoring

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-CREDENTIAL-EXISTS (err u201))
(define-constant ERR-CREDENTIAL-NOT-FOUND (err u202))
(define-constant ERR-INVALID-ISSUER (err u203))
(define-constant ERR-EXPIRED-CREDENTIAL (err u204))
(define-constant ERR-INVALID-DATA (err u205))
(define-constant ERR-ALREADY-REVOKED (err u206))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u207))
(define-constant ERR-CONTRACT-PAUSED (err u208))

;; Data structures
(define-map credentials
    { owner: principal, credential-id: (string-ascii 50) }
    {
        credential-type: (string-ascii 50),
        issuer: principal,
        issued-at: uint,
        expires-at: uint,
        is-revoked: bool,
        revoked-at: uint,
        credential-data: (string-ascii 1000),
        verification-hash: (buff 32),
        trust-level: uint,
        metadata: (string-ascii 500)
    }
)

(define-map issuers
    { issuer: principal }
    {
        issuer-name: (string-ascii 100),
        is-verified: bool,
        trust-score: uint,
        total-issued: uint,
        total-revoked: uint,
        registration-date: uint,
        specializations: (list 10 (string-ascii 50))
    }
)

(define-map credential-verifications
    { credential-owner: principal, credential-id: (string-ascii 50), verifier: principal }
    {
        verification-status: (string-ascii 20),
        verified-at: uint,
        verification-notes: (string-ascii 500),
        trust-score-impact: int
    }
)

(define-map owner-credentials
    { owner: principal }
    {
        total-credentials: uint,
        verified-credentials: uint,
        expired-credentials: uint,
        revoked-credentials: uint,
        overall-trust-score: uint,
        last-credential-date: uint
    }
)

(define-map credential-templates
    { template-id: (string-ascii 50) }
    {
        template-name: (string-ascii 100),
        required-fields: (list 20 (string-ascii 50)),
        validation-rules: (string-ascii 500),
        created-by: principal,
        is-active: bool,
        usage-count: uint
    }
)

;; Data variables
(define-data-var total-credentials uint u0)
(define-data-var total-issuers uint u0)
(define-data-var contract-paused bool false)
(define-data-var credential-fee uint u50000)
(define-data-var verification-reward uint u10000)

;; Public functions

;; Register as credential issuer
(define-public (register-issuer
    (issuer-name (string-ascii 100))
    (specializations (list 10 (string-ascii 50)))
)
    (let
        (
            (issuer tx-sender)
        )
        (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
        (asserts! (> (len issuer-name) u0) ERR-INVALID-DATA)
        (asserts! (is-none (map-get? issuers { issuer: issuer })) ERR-CREDENTIAL-EXISTS)
        
        (map-set issuers
            { issuer: issuer }
            {
                issuer-name: issuer-name,
                is-verified: false,
                trust-score: u50,
                total-issued: u0,
                total-revoked: u0,
                registration-date: stacks-block-height,
                specializations: specializations
            }
        )
        
        (var-set total-issuers (+ (var-get total-issuers) u1))
        (ok true)
    )
)

;; Issue a new credential
(define-public (issue-credential
    (recipient principal)
    (credential-id (string-ascii 50))
    (credential-type (string-ascii 50))
    (credential-data (string-ascii 1000))
    (verification-hash (buff 32))
    (expires-in-blocks uint)
    (trust-level uint)
    (metadata (string-ascii 500))
)
    (let
        (
            (issuer tx-sender)
            (issuer-info (unwrap! (map-get? issuers { issuer: issuer }) ERR-INVALID-ISSUER))
            (expires-at (+ stacks-block-height expires-in-blocks))
            (owner-stats (default-to 
                {
                    total-credentials: u0,
                    verified-credentials: u0,
                    expired-credentials: u0,
                    revoked-credentials: u0,
                    overall-trust-score: u50,
                    last-credential-date: u0
                }
                (map-get? owner-credentials { owner: recipient })
            ))
        )
        (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
        (asserts! (> (len credential-id) u0) ERR-INVALID-DATA)
        (asserts! (> (len credential-type) u0) ERR-INVALID-DATA)
        (asserts! (<= trust-level u100) ERR-INVALID-DATA)
        (asserts! (is-none (map-get? credentials { owner: recipient, credential-id: credential-id })) ERR-CREDENTIAL-EXISTS)
        
        ;; Issue the credential
        (map-set credentials
            { owner: recipient, credential-id: credential-id }
            {
                credential-type: credential-type,
                issuer: issuer,
                issued-at: stacks-block-height,
                expires-at: expires-at,
                is-revoked: false,
                revoked-at: u0,
                credential-data: credential-data,
                verification-hash: verification-hash,
                trust-level: trust-level,
                metadata: metadata
            }
        )
        
        ;; Update issuer stats
        (map-set issuers
            { issuer: issuer }
            (merge issuer-info {
                total-issued: (+ (get total-issued issuer-info) u1)
            })
        )
        
        ;; Update owner stats
        (map-set owner-credentials
            { owner: recipient }
            (merge owner-stats {
                total-credentials: (+ (get total-credentials owner-stats) u1),
                last-credential-date: stacks-block-height,
                overall-trust-score: (if (<= (+ (get overall-trust-score owner-stats) u5) u100) (+ (get overall-trust-score owner-stats) u5) u100)
            })
        )
        
        (var-set total-credentials (+ (var-get total-credentials) u1))
        (ok true)
    )
)

;; Verify a credential
(define-public (verify-credential
    (credential-owner principal)
    (credential-id (string-ascii 50))
    (verification-status (string-ascii 20))
    (verification-notes (string-ascii 500))
    (trust-score-impact int)
)
    (let
        (
            (verifier tx-sender)
            (credential (unwrap! (map-get? credentials { owner: credential-owner, credential-id: credential-id }) ERR-CREDENTIAL-NOT-FOUND))
            (owner-stats (unwrap! (map-get? owner-credentials { owner: credential-owner }) ERR-CREDENTIAL-NOT-FOUND))
        )
        (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
        (asserts! (not (get is-revoked credential)) ERR-ALREADY-REVOKED)
        (asserts! (< stacks-block-height (get expires-at credential)) ERR-EXPIRED-CREDENTIAL)
        (asserts! (> (len verification-status) u0) ERR-INVALID-DATA)
        
        ;; Record verification
        (map-set credential-verifications
            { credential-owner: credential-owner, credential-id: credential-id, verifier: verifier }
            {
                verification-status: verification-status,
                verified-at: stacks-block-height,
                verification-notes: verification-notes,
                trust-score-impact: trust-score-impact
            }
        )
        
        ;; Update owner stats if verified positively
        (if (is-eq verification-status "verified")
            (map-set owner-credentials
                { owner: credential-owner }
                (merge owner-stats {
                    verified-credentials: (+ (get verified-credentials owner-stats) u1),
                    overall-trust-score: (let ((new-score (+ (get overall-trust-score owner-stats) (if (> trust-score-impact 0) (to-uint trust-score-impact) u0)))) (if (<= new-score u100) new-score u100))
                })
            )
            true
        )
        
        (ok true)
    )
)

;; Revoke a credential
(define-public (revoke-credential
    (credential-owner principal)
    (credential-id (string-ascii 50))
)
    (let
        (
            (issuer tx-sender)
            (credential (unwrap! (map-get? credentials { owner: credential-owner, credential-id: credential-id }) ERR-CREDENTIAL-NOT-FOUND))
            (issuer-info (unwrap! (map-get? issuers { issuer: issuer }) ERR-INVALID-ISSUER))
            (owner-stats (unwrap! (map-get? owner-credentials { owner: credential-owner }) ERR-CREDENTIAL-NOT-FOUND))
        )
        (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
        (asserts! (is-eq (get issuer credential) issuer) ERR-NOT-AUTHORIZED)
        (asserts! (not (get is-revoked credential)) ERR-ALREADY-REVOKED)
        
        ;; Revoke the credential
        (map-set credentials
            { owner: credential-owner, credential-id: credential-id }
            (merge credential {
                is-revoked: true,
                revoked-at: stacks-block-height
            })
        )
        
        ;; Update issuer stats
        (map-set issuers
            { issuer: issuer }
            (merge issuer-info {
                total-revoked: (+ (get total-revoked issuer-info) u1)
            })
        )
        
        ;; Update owner stats
        (map-set owner-credentials
            { owner: credential-owner }
            (merge owner-stats {
                revoked-credentials: (+ (get revoked-credentials owner-stats) u1),
                overall-trust-score: (if (>= (get overall-trust-score owner-stats) u10) (- (get overall-trust-score owner-stats) u10) u0)
            })
        )
        
        (ok true)
    )
)

;; Create credential template
(define-public (create-credential-template
    (template-id (string-ascii 50))
    (template-name (string-ascii 100))
    (required-fields (list 20 (string-ascii 50)))
    (validation-rules (string-ascii 500))
)
    (let
        (
            (creator tx-sender)
        )
        (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
        (asserts! (> (len template-id) u0) ERR-INVALID-DATA)
        (asserts! (> (len template-name) u0) ERR-INVALID-DATA)
        (asserts! (is-none (map-get? credential-templates { template-id: template-id })) ERR-CREDENTIAL-EXISTS)
        
        (map-set credential-templates
            { template-id: template-id }
            {
                template-name: template-name,
                required-fields: required-fields,
                validation-rules: validation-rules,
                created-by: creator,
                is-active: true,
                usage-count: u0
            }
        )
        (ok true)
    )
)

;; Read-only functions

;; Get credential details
(define-read-only (get-credential (owner principal) (credential-id (string-ascii 50)))
    (map-get? credentials { owner: owner, credential-id: credential-id })
)

;; Get issuer information
(define-read-only (get-issuer (issuer principal))
    (map-get? issuers { issuer: issuer })
)

;; Get owner credential stats
(define-read-only (get-owner-credentials (owner principal))
    (map-get? owner-credentials { owner: owner })
)

;; Get credential verification
(define-read-only (get-credential-verification (credential-owner principal) (credential-id (string-ascii 50)) (verifier principal))
    (map-get? credential-verifications { credential-owner: credential-owner, credential-id: credential-id, verifier: verifier })
)

;; Check if credential is valid
(define-read-only (is-credential-valid (owner principal) (credential-id (string-ascii 50)))
    (let
        (
            (credential (map-get? credentials { owner: owner, credential-id: credential-id }))
        )
        (if (is-some credential)
            (let
                (
                    (cred (unwrap-panic credential))
                )
                (and
                    (not (get is-revoked cred))
                    (< stacks-block-height (get expires-at cred))
                )
            )
            false
        )
    )
)

;; Get credential template
(define-read-only (get-credential-template (template-id (string-ascii 50)))
    (map-get? credential-templates { template-id: template-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-credentials: (var-get total-credentials),
        total-issuers: (var-get total-issuers),
        contract-paused: (var-get contract-paused),
        credential-fee: (var-get credential-fee),
        verification-reward: (var-get verification-reward)
    }
)

;; Calculate trust score for an owner
(define-read-only (calculate-trust-score (owner principal))
    (let
        (
            (stats (map-get? owner-credentials { owner: owner }))
        )
        (if (is-some stats)
            (let
                (
                    (owner-stats (unwrap-panic stats))
                    (total (get total-credentials owner-stats))
                    (verified (get verified-credentials owner-stats))
                    (revoked (get revoked-credentials owner-stats))
                )
                (if (> total u0)
                    (let
                        (
                            (verification-ratio (/ (* verified u100) total))
                            (revocation-penalty (if (> revoked u0) (* revoked u10) u0))
                            (base-score (get overall-trust-score owner-stats))
                        )
                        (let ((final-score (if (>= base-score revocation-penalty) (- base-score revocation-penalty) u0))) (if (<= final-score u100) final-score u100))
                    )
                    u50
                )
            )
            u50
        )
    )
)

;; Admin functions

;; Verify issuer (admin only)
(define-public (verify-issuer (issuer principal) (trust-score uint))
    (let
        (
            (issuer-info (unwrap! (map-get? issuers { issuer: issuer }) ERR-INVALID-ISSUER))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= trust-score u100) ERR-INVALID-DATA)
        
        (map-set issuers
            { issuer: issuer }
            (merge issuer-info {
                is-verified: true,
                trust-score: trust-score
            })
        )
        (ok true)
    )
)

;; Pause/unpause contract
(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Update fees
(define-public (update-fees (new-credential-fee uint) (new-verification-reward uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set credential-fee new-credential-fee)
        (var-set verification-reward new-verification-reward)
        (ok true)
    )
)
