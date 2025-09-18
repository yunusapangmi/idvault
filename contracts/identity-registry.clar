;; IdVault Identity Registry Contract
;; Manages user identity profiles and core personal information
;; Provides secure, decentralized identity management with access control

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-IDENTITY-EXISTS (err u101))
(define-constant ERR-IDENTITY-NOT-FOUND (err u102))
(define-constant ERR-INVALID-PERMISSION (err u103))
(define-constant ERR-PERMISSION-DENIED (err u104))
(define-constant ERR-INVALID-DATA (err u105))
(define-constant ERR-ALREADY-VERIFIED (err u106))
(define-constant ERR-NOT-VERIFIED (err u107))

;; Data structures
(define-map identities
    { owner: principal }
    {
        full-name: (string-ascii 100),
        email: (string-ascii 100),
        phone: (string-ascii 20),
        date-of-birth: (string-ascii 10),
        nationality: (string-ascii 50),
        profile-hash: (buff 32),
        created-at: uint,
        updated-at: uint,
        is-verified: bool,
        verification-level: uint
    }
)

(define-map access-permissions
    { identity-owner: principal, accessor: principal }
    {
        can-view-basic: bool,
        can-view-contact: bool,
        can-view-personal: bool,
        can-verify: bool,
        granted-at: uint,
        expires-at: uint
    }
)

(define-map verification-requests
    { identity-owner: principal, verifier: principal }
    {
        request-type: (string-ascii 50),
        status: (string-ascii 20),
        requested-at: uint,
        processed-at: uint,
        verification-data: (string-ascii 500)
    }
)

(define-map identity-stats
    { owner: principal }
    {
        total-verifications: uint,
        last-verification: uint,
        trust-score: uint,
        access-count: uint
    }
)

;; Data variables
(define-data-var total-identities uint u0)
(define-data-var contract-paused bool false)
(define-data-var verification-fee uint u100000)

;; Public functions

;; Create a new identity profile
(define-public (create-identity
    (full-name (string-ascii 100))
    (email (string-ascii 100))
    (phone (string-ascii 20))
    (date-of-birth (string-ascii 10))
    (nationality (string-ascii 50))
    (profile-hash (buff 32))
)
    (let
        (
            (identity-owner tx-sender)
            (current-block stacks-block-height)
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (> (len full-name) u0) ERR-INVALID-DATA)
        (asserts! (> (len email) u0) ERR-INVALID-DATA)
        (asserts! (is-none (map-get? identities { owner: identity-owner })) ERR-IDENTITY-EXISTS)
        
        (map-set identities
            { owner: identity-owner }
            {
                full-name: full-name,
                email: email,
                phone: phone,
                date-of-birth: date-of-birth,
                nationality: nationality,
                profile-hash: profile-hash,
                created-at: current-block,
                updated-at: current-block,
                is-verified: false,
                verification-level: u0
            }
        )
        
        (map-set identity-stats
            { owner: identity-owner }
            {
                total-verifications: u0,
                last-verification: u0,
                trust-score: u50,
                access-count: u0
            }
        )
        
        (var-set total-identities (+ (var-get total-identities) u1))
        (ok true)
    )
)

;; Update existing identity information
(define-public (update-identity
    (full-name (string-ascii 100))
    (email (string-ascii 100))
    (phone (string-ascii 20))
    (profile-hash (buff 32))
)
    (let
        (
            (identity-owner tx-sender)
            (existing-identity (unwrap! (map-get? identities { owner: identity-owner }) ERR-IDENTITY-NOT-FOUND))
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (> (len full-name) u0) ERR-INVALID-DATA)
        (asserts! (> (len email) u0) ERR-INVALID-DATA)
        
        (map-set identities
            { owner: identity-owner }
            (merge existing-identity {
                full-name: full-name,
                email: email,
                phone: phone,
                profile-hash: profile-hash,
                updated-at: stacks-block-height
            })
        )
        (ok true)
    )
)

;; Grant access permissions to another user
(define-public (grant-access
    (accessor principal)
    (can-view-basic bool)
    (can-view-contact bool)
    (can-view-personal bool)
    (can-verify bool)
    (duration uint)
)
    (let
        (
            (identity-owner tx-sender)
            (expires-at (+ stacks-block-height duration))
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? identities { owner: identity-owner })) ERR-IDENTITY-NOT-FOUND)
        (asserts! (not (is-eq identity-owner accessor)) ERR-INVALID-PERMISSION)
        
        (map-set access-permissions
            { identity-owner: identity-owner, accessor: accessor }
            {
                can-view-basic: can-view-basic,
                can-view-contact: can-view-contact,
                can-view-personal: can-view-personal,
                can-verify: can-verify,
                granted-at: stacks-block-height,
                expires-at: expires-at
            }
        )
        (ok true)
    )
)

;; Revoke access permissions
(define-public (revoke-access (accessor principal))
    (let
        (
            (identity-owner tx-sender)
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? identities { owner: identity-owner })) ERR-IDENTITY-NOT-FOUND)
        
        (map-delete access-permissions { identity-owner: identity-owner, accessor: accessor })
        (ok true)
    )
)

;; Submit verification request
(define-public (submit-verification-request
    (verifier principal)
    (request-type (string-ascii 50))
    (verification-data (string-ascii 500))
)
    (let
        (
            (identity-owner tx-sender)
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? identities { owner: identity-owner })) ERR-IDENTITY-NOT-FOUND)
        (asserts! (> (len request-type) u0) ERR-INVALID-DATA)
        
        (map-set verification-requests
            { identity-owner: identity-owner, verifier: verifier }
            {
                request-type: request-type,
                status: "pending",
                requested-at: stacks-block-height,
                processed-at: u0,
                verification-data: verification-data
            }
        )
        (ok true)
    )
)

;; Process verification request (verifier only)
(define-public (process-verification
    (identity-owner principal)
    (approved bool)
    (verification-level uint)
)
    (let
        (
            (verifier tx-sender)
            (request (unwrap! (map-get? verification-requests { identity-owner: identity-owner, verifier: verifier }) ERR-IDENTITY-NOT-FOUND))
            (identity (unwrap! (map-get? identities { owner: identity-owner }) ERR-IDENTITY-NOT-FOUND))
            (stats (unwrap! (map-get? identity-stats { owner: identity-owner }) ERR-IDENTITY-NOT-FOUND))
        )
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status request) "pending") ERR-ALREADY-VERIFIED)
        
        (map-set verification-requests
            { identity-owner: identity-owner, verifier: verifier }
            (merge request {
                status: (if approved "approved" "rejected"),
                processed-at: stacks-block-height
            })
        )
        
        (if approved
            (begin
                (map-set identities
                    { owner: identity-owner }
                    (merge identity {
                        is-verified: true,
                        verification-level: verification-level,
                        updated-at: stacks-block-height
                    })
                )
                (map-set identity-stats
                    { owner: identity-owner }
                    (merge stats {
                        total-verifications: (+ (get total-verifications stats) u1),
                        last-verification: stacks-block-height,
                        trust-score: (if (<= (+ (get trust-score stats) u10) u100) (+ (get trust-score stats) u10) u100)
                    })
                )
            )
            true
        )
        (ok approved)
    )
)

;; Read-only functions

;; Get identity information (with access control)
(define-read-only (get-identity (owner principal))
    (let
        (
            (caller tx-sender)
            (identity (map-get? identities { owner: owner }))
            (permission (map-get? access-permissions { identity-owner: owner, accessor: caller }))
        )
        (if (or (is-eq caller owner) (is-eq caller CONTRACT-OWNER))
            identity
            (if (and (is-some permission) (< stacks-block-height (get expires-at (unwrap-panic permission))))
                (let
                    (
                        (perms (unwrap-panic permission))
                        (full-identity (unwrap-panic identity))
                    )
                    (some {
                        full-name: (if (get can-view-basic perms) (get full-name full-identity) ""),
                        email: (if (get can-view-contact perms) (get email full-identity) ""),
                        phone: (if (get can-view-contact perms) (get phone full-identity) ""),
                        date-of-birth: (if (get can-view-personal perms) (get date-of-birth full-identity) ""),
                        nationality: (if (get can-view-personal perms) (get nationality full-identity) ""),
                        profile-hash: (get profile-hash full-identity),
                        created-at: (get created-at full-identity),
                        updated-at: (get updated-at full-identity),
                        is-verified: (get is-verified full-identity),
                        verification-level: (get verification-level full-identity)
                    })
                )
                none
            )
        )
    )
)

;; Get identity stats
(define-read-only (get-identity-stats (owner principal))
    (map-get? identity-stats { owner: owner })
)

;; Check access permissions
(define-read-only (has-access (identity-owner principal) (accessor principal))
    (let
        (
            (permission (map-get? access-permissions { identity-owner: identity-owner, accessor: accessor }))
        )
        (if (is-some permission)
            (< stacks-block-height (get expires-at (unwrap-panic permission)))
            false
        )
    )
)

;; Get verification request status
(define-read-only (get-verification-request (identity-owner principal) (verifier principal))
    (map-get? verification-requests { identity-owner: identity-owner, verifier: verifier })
)

;; Get contract stats
(define-read-only (get-contract-stats)
    {
        total-identities: (var-get total-identities),
        contract-paused: (var-get contract-paused),
        verification-fee: (var-get verification-fee)
    }
)

;; Admin functions

;; Pause/unpause contract (owner only)
(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Set verification fee (owner only)
(define-public (set-verification-fee (fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set verification-fee fee)
        (ok true)
    )
)

;; title: identity-registry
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

