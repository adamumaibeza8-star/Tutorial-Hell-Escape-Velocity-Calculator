;; Portfolio Project Inception Loop Smart Contract
;; Detects when your portfolio site becomes your only project, redesigned quarterly
;; Tracks developer behavior patterns to identify meta-work vs actual development

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-INPUT (err u101))
(define-constant ERR-PORTFOLIO-NOT-FOUND (err u102))
(define-constant ERR-PROJECT-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-EXISTS (err u104))
(define-constant ERR-INVALID-DATE (err u105))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data variables for tracking global statistics
(define-data-var total-developers uint u0)
(define-data-var total-redesigns uint u0)
(define-data-var total-projects uint u0)

;; Developer profile structure
(define-map developer-profiles
  principal
  {
    portfolio-redesigns: uint,
    total-projects: uint,
    last-redesign-block: uint,
    first-registration-block: uint,
    is-active: bool,
    inception-score: uint
  }
)

;; Portfolio redesign history
(define-map redesign-history
  { developer: principal, redesign-id: uint }
  {
    timestamp-block: uint,
    reason: (string-ascii 100),
    time-since-last: uint,
    is-meta-work: bool
  }
)

;; Project diversity tracking
(define-map project-registry
  { developer: principal, project-id: uint }
  {
    project-name: (string-ascii 50),
    is-portfolio: bool,
    creation-block: uint,
    last-update-block: uint,
    update-count: uint
  }
)

;; Developer project counter
(define-map developer-project-count
  principal
  uint
)

;; Developer redesign counter
(define-map developer-redesign-count
  principal
  uint
)

;; Read-only functions

;; Get developer profile
(define-read-only (get-developer-profile (developer principal))
  (ok (map-get? developer-profiles developer))
)

;; Get portfolio redesign count
(define-read-only (get-redesign-count (developer principal))
  (ok (default-to u0 (map-get? developer-redesign-count developer)))
)

;; Get project count
(define-read-only (get-project-count (developer principal))
  (ok (default-to u0 (map-get? developer-project-count developer)))
)

;; Get redesign history
(define-read-only (get-redesign-history (developer principal) (redesign-id uint))
  (ok (map-get? redesign-history { developer: developer, redesign-id: redesign-id }))
)

;; Get project details
(define-read-only (get-project-details (developer principal) (project-id uint))
  (ok (map-get? project-registry { developer: developer, project-id: project-id }))
)

;; Calculate inception score (higher = more stuck in loop)
(define-read-only (calculate-inception-score (developer principal))
  (let
    (
      (profile (map-get? developer-profiles developer))
    )
    (match profile
      profile-data
      (let
        (
          (redesigns (get portfolio-redesigns profile-data))
          (projects (get total-projects profile-data))
          (blocks-active (- stacks-block-height (get first-registration-block profile-data)))
        )
        (if (is-eq projects u0)
          (ok u100) ;; Max score if only portfolio exists
          (ok (/ (* redesigns u100) (+ projects u1)))
        )
      )
      ERR-PORTFOLIO-NOT-FOUND
    )
  )
)

;; Check if developer is in inception loop (score > 50)
(define-read-only (is-in-inception-loop (developer principal))
  (match (calculate-inception-score developer)
    score (ok (> score u50))
    error (err error)
  )
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-developers: (var-get total-developers),
    total-redesigns: (var-get total-redesigns),
    total-projects: (var-get total-projects),
    average-projects-per-dev: (if (> (var-get total-developers) u0)
      (/ (var-get total-projects) (var-get total-developers))
      u0
    )
  })
)

;; Get time since last redesign
(define-read-only (get-time-since-last-redesign (developer principal))
  (match (map-get? developer-profiles developer)
    profile
    (ok (- stacks-block-height (get last-redesign-block profile)))
    ERR-PORTFOLIO-NOT-FOUND
  )
)

;; Public functions

;; Register as a new developer
(define-public (register-developer)
  (let
    (
      (existing-profile (map-get? developer-profiles tx-sender))
    )
    (if (is-some existing-profile)
      ERR-ALREADY-EXISTS
      (begin
        (map-set developer-profiles tx-sender {
          portfolio-redesigns: u0,
          total-projects: u0,
          last-redesign-block: stacks-block-height,
          first-registration-block: stacks-block-height,
          is-active: true,
          inception-score: u0
        })
        (map-set developer-project-count tx-sender u0)
        (map-set developer-redesign-count tx-sender u0)
        (var-set total-developers (+ (var-get total-developers) u1))
        (ok true)
      )
    )
  )
)

;; Record a portfolio redesign
(define-public (record-portfolio-redesign (reason (string-ascii 100)))
  (let
    (
      (profile (unwrap! (map-get? developer-profiles tx-sender) ERR-PORTFOLIO-NOT-FOUND))
      (current-redesign-count (default-to u0 (map-get? developer-redesign-count tx-sender)))
      (time-since-last (- stacks-block-height (get last-redesign-block profile)))
    )
    ;; Update redesign history
    (map-set redesign-history
      { developer: tx-sender, redesign-id: current-redesign-count }
      {
        timestamp-block: stacks-block-height,
        reason: reason,
        time-since-last: time-since-last,
        is-meta-work: true
      }
    )
    ;; Update developer profile
    (map-set developer-profiles tx-sender
      (merge profile {
        portfolio-redesigns: (+ (get portfolio-redesigns profile) u1),
        last-redesign-block: stacks-block-height
      })
    )
    ;; Update counters
    (map-set developer-redesign-count tx-sender (+ current-redesign-count u1))
    (var-set total-redesigns (+ (var-get total-redesigns) u1))
    (ok true)
  )
)

;; Add a new project (non-portfolio)
(define-public (add-project (project-name (string-ascii 50)) (is-portfolio bool))
  (let
    (
      (profile (unwrap! (map-get? developer-profiles tx-sender) ERR-PORTFOLIO-NOT-FOUND))
      (current-project-count (default-to u0 (map-get? developer-project-count tx-sender)))
    )
    (if (> (len project-name) u0)
      (begin
        ;; Add project to registry
        (map-set project-registry
          { developer: tx-sender, project-id: current-project-count }
          {
            project-name: project-name,
            is-portfolio: is-portfolio,
            creation-block: stacks-block-height,
            last-update-block: stacks-block-height,
            update-count: u0
          }
        )
        ;; Update developer profile if not portfolio
        (if (not is-portfolio)
          (map-set developer-profiles tx-sender
            (merge profile {
              total-projects: (+ (get total-projects profile) u1)
            })
          )
          true
        )
        ;; Update counters
        (map-set developer-project-count tx-sender (+ current-project-count u1))
        (if (not is-portfolio)
          (var-set total-projects (+ (var-get total-projects) u1))
          true
        )
        (ok true)
      )
      ERR-INVALID-INPUT
    )
  )
)

;; Update project (tracks if developer keeps updating same projects)
(define-public (update-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? project-registry { developer: tx-sender, project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    )
    (map-set project-registry
      { developer: tx-sender, project-id: project-id }
      (merge project {
        last-update-block: stacks-block-height,
        update-count: (+ (get update-count project) u1)
      })
    )
    (ok true)
  )
)

;; Deactivate developer profile
(define-public (deactivate-profile)
  (let
    (
      (profile (unwrap! (map-get? developer-profiles tx-sender) ERR-PORTFOLIO-NOT-FOUND))
    )
    (map-set developer-profiles tx-sender
      (merge profile { is-active: false })
    )
    (ok true)
  )
)

;; Reactivate developer profile
(define-public (reactivate-profile)
  (let
    (
      (profile (unwrap! (map-get? developer-profiles tx-sender) ERR-PORTFOLIO-NOT-FOUND))
    )
    (map-set developer-profiles tx-sender
      (merge profile { is-active: true })
    )
    (ok true)
  )
)

;; title: portfolio-project-inception-loop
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

