;; Course Completion Rate Reality Check Smart Contract
;; Compares Udemy library size to courses finished beyond 'Section 2: Introduction'
;; Tracks course hoarding vs actual learning progress

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-INPUT (err u201))
(define-constant ERR-LEARNER-NOT-FOUND (err u202))
(define-constant ERR-COURSE-NOT-FOUND (err u203))
(define-constant ERR-ALREADY-EXISTS (err u204))
(define-constant ERR-INVALID-SECTION (err u205))
(define-constant ERR-SECTION-ALREADY-COMPLETE (err u206))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data variables for tracking global statistics
(define-data-var total-learners uint u0)
(define-data-var total-courses-purchased uint u0)
(define-data-var total-courses-completed uint u0)
(define-data-var total-sections-completed uint u0)

;; Learner profile structure
(define-map learner-profiles
  principal
  {
    courses-purchased: uint,
    courses-completed: uint,
    courses-abandoned-section-2: uint,
    total-sections-completed: uint,
    registration-block: uint,
    is-active: bool,
    completion-rate: uint
  }
)

;; Course library tracking
(define-map course-library
  { learner: principal, course-id: uint }
  {
    course-title: (string-ascii 100),
    total-sections: uint,
    sections-completed: uint,
    purchase-block: uint,
    last-activity-block: uint,
    is-completed: bool,
    abandoned-at-section: uint
  }
)

;; Section completion history
(define-map section-completion-log
  { learner: principal, course-id: uint, section-number: uint }
  {
    completion-block: uint,
    time-spent-blocks: uint,
    is-introduction: bool
  }
)

;; Course counter per learner
(define-map learner-course-count
  principal
  uint
)

;; Read-only functions

;; Get learner profile
(define-read-only (get-learner-profile (learner principal))
  (ok (map-get? learner-profiles learner))
)

;; Get course details
(define-read-only (get-course-details (learner principal) (course-id uint))
  (ok (map-get? course-library { learner: learner, course-id: course-id }))
)

;; Get section completion
(define-read-only (get-section-completion (learner principal) (course-id uint) (section-number uint))
  (ok (map-get? section-completion-log { learner: learner, course-id: course-id, section-number: section-number }))
)

;; Calculate completion rate percentage
(define-read-only (calculate-completion-rate (learner principal))
  (match (map-get? learner-profiles learner)
    profile
    (let
      (
        (purchased (get courses-purchased profile))
        (completed (get courses-completed profile))
      )
      (if (is-eq purchased u0)
        (ok u0)
        (ok (/ (* completed u100) purchased))
      )
    )
    ERR-LEARNER-NOT-FOUND
  )
)

;; Check if learner is a course hoarder (completion rate < 20%)
(define-read-only (is-course-hoarder (learner principal))
  (match (calculate-completion-rate learner)
    rate (ok (< rate u20))
    error (err error)
  )
)

;; Calculate section 2 abandonment rate
(define-read-only (calculate-section-2-abandonment-rate (learner principal))
  (match (map-get? learner-profiles learner)
    profile
    (let
      (
        (purchased (get courses-purchased profile))
        (abandoned (get courses-abandoned-section-2 profile))
      )
      (if (is-eq purchased u0)
        (ok u0)
        (ok (/ (* abandoned u100) purchased))
      )
    )
    ERR-LEARNER-NOT-FOUND
  )
)

;; Get average sections per course
(define-read-only (get-average-sections-completed (learner principal))
  (match (map-get? learner-profiles learner)
    profile
    (let
      (
        (purchased (get courses-purchased profile))
        (sections (get total-sections-completed profile))
      )
      (if (is-eq purchased u0)
        (ok u0)
        (ok (/ sections purchased))
      )
    )
    ERR-LEARNER-NOT-FOUND
  )
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-learners: (var-get total-learners),
    total-courses-purchased: (var-get total-courses-purchased),
    total-courses-completed: (var-get total-courses-completed),
    total-sections-completed: (var-get total-sections-completed),
    global-completion-rate: (if (> (var-get total-courses-purchased) u0)
      (/ (* (var-get total-courses-completed) u100) (var-get total-courses-purchased))
      u0
    )
  })
)

;; Check if course is stale (no activity in 1000 blocks)
(define-read-only (is-course-stale (learner principal) (course-id uint))
  (match (map-get? course-library { learner: learner, course-id: course-id })
    course
    (ok (> (- stacks-block-height (get last-activity-block course)) u1000))
    ERR-COURSE-NOT-FOUND
  )
)

;; Get total course count for learner
(define-read-only (get-course-count (learner principal))
  (ok (default-to u0 (map-get? learner-course-count learner)))
)

;; Public functions

;; Register as a new learner
(define-public (register-learner)
  (let
    (
      (existing-profile (map-get? learner-profiles tx-sender))
    )
    (if (is-some existing-profile)
      ERR-ALREADY-EXISTS
      (begin
        (map-set learner-profiles tx-sender {
          courses-purchased: u0,
          courses-completed: u0,
          courses-abandoned-section-2: u0,
          total-sections-completed: u0,
          registration-block: stacks-block-height,
          is-active: true,
          completion-rate: u0
        })
        (map-set learner-course-count tx-sender u0)
        (var-set total-learners (+ (var-get total-learners) u1))
        (ok true)
      )
    )
  )
)

;; Add a course to library
(define-public (add-course (course-title (string-ascii 100)) (total-sections uint))
  (let
    (
      (profile (unwrap! (map-get? learner-profiles tx-sender) ERR-LEARNER-NOT-FOUND))
      (current-course-count (default-to u0 (map-get? learner-course-count tx-sender)))
    )
    (if (and (> (len course-title) u0) (> total-sections u0))
      (begin
        ;; Add course to library
        (map-set course-library
          { learner: tx-sender, course-id: current-course-count }
          {
            course-title: course-title,
            total-sections: total-sections,
            sections-completed: u0,
            purchase-block: stacks-block-height,
            last-activity-block: stacks-block-height,
            is-completed: false,
            abandoned-at-section: u0
          }
        )
        ;; Update learner profile
        (map-set learner-profiles tx-sender
          (merge profile {
            courses-purchased: (+ (get courses-purchased profile) u1)
          })
        )
        ;; Update counters
        (map-set learner-course-count tx-sender (+ current-course-count u1))
        (var-set total-courses-purchased (+ (var-get total-courses-purchased) u1))
        (ok true)
      )
      ERR-INVALID-INPUT
    )
  )
)

;; Complete a section
(define-public (complete-section (course-id uint) (section-number uint) (time-spent-blocks uint))
  (let
    (
      (profile (unwrap! (map-get? learner-profiles tx-sender) ERR-LEARNER-NOT-FOUND))
      (course (unwrap! (map-get? course-library { learner: tx-sender, course-id: course-id }) ERR-COURSE-NOT-FOUND))
      (existing-completion (map-get? section-completion-log { learner: tx-sender, course-id: course-id, section-number: section-number }))
    )
    (if (is-some existing-completion)
      ERR-SECTION-ALREADY-COMPLETE
      (if (and (> section-number u0) (<= section-number (get total-sections course)))
        (begin
          ;; Log section completion
          (map-set section-completion-log
            { learner: tx-sender, course-id: course-id, section-number: section-number }
            {
              completion-block: stacks-block-height,
              time-spent-blocks: time-spent-blocks,
              is-introduction: (<= section-number u2)
            }
          )
          ;; Update course
          (let
            (
              (new-sections-completed (+ (get sections-completed course) u1))
              (is-now-completed (is-eq new-sections-completed (get total-sections course)))
            )
            (map-set course-library
              { learner: tx-sender, course-id: course-id }
              (merge course {
                sections-completed: new-sections-completed,
                last-activity-block: stacks-block-height,
                is-completed: is-now-completed
              })
            )
            ;; Update profile
            (map-set learner-profiles tx-sender
              (merge profile {
                total-sections-completed: (+ (get total-sections-completed profile) u1),
                courses-completed: (if is-now-completed
                  (+ (get courses-completed profile) u1)
                  (get courses-completed profile)
                )
              })
            )
            ;; Update global counters
            (var-set total-sections-completed (+ (var-get total-sections-completed) u1))
            (if is-now-completed
              (var-set total-courses-completed (+ (var-get total-courses-completed) u1))
              true
            )
            (ok true)
          )
        )
        ERR-INVALID-SECTION
      )
    )
  )
)

;; Mark course as abandoned
(define-public (mark-course-abandoned (course-id uint) (abandoned-at-section uint))
  (let
    (
      (profile (unwrap! (map-get? learner-profiles tx-sender) ERR-LEARNER-NOT-FOUND))
      (course (unwrap! (map-get? course-library { learner: tx-sender, course-id: course-id }) ERR-COURSE-NOT-FOUND))
    )
    (begin
      ;; Update course
      (map-set course-library
        { learner: tx-sender, course-id: course-id }
        (merge course {
          abandoned-at-section: abandoned-at-section,
          last-activity-block: stacks-block-height
        })
      )
      ;; Update profile if abandoned at section 2 or earlier
      (if (<= abandoned-at-section u2)
        (map-set learner-profiles tx-sender
          (merge profile {
            courses-abandoned-section-2: (+ (get courses-abandoned-section-2 profile) u1)
          })
        )
        true
      )
      (ok true)
    )
  )
)

;; Update course activity (for tracking stale courses)
(define-public (update-course-activity (course-id uint))
  (let
    (
      (course (unwrap! (map-get? course-library { learner: tx-sender, course-id: course-id }) ERR-COURSE-NOT-FOUND))
    )
    (map-set course-library
      { learner: tx-sender, course-id: course-id }
      (merge course {
        last-activity-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Deactivate learner profile
(define-public (deactivate-profile)
  (let
    (
      (profile (unwrap! (map-get? learner-profiles tx-sender) ERR-LEARNER-NOT-FOUND))
    )
    (map-set learner-profiles tx-sender
      (merge profile { is-active: false })
    )
    (ok true)
  )
)

;; Reactivate learner profile
(define-public (reactivate-profile)
  (let
    (
      (profile (unwrap! (map-get? learner-profiles tx-sender) ERR-LEARNER-NOT-FOUND))
    )
    (map-set learner-profiles tx-sender
      (merge profile { is-active: true })
    )
    (ok true)
  )
)

;; title: course-completion-rate-reality-check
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

