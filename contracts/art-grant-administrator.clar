;; title: art-grant-administrator
;; version: 1.0.0
;; summary: Municipal Public Art Grant Program Administration Contract
;; description: Manages artist applications, review panels, grant awards, and project tracking for public art funding

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-already-awarded (err u107))
(define-constant err-invalid-score (err u108))

;; Application status constants
(define-constant status-submitted u1)
(define-constant status-under-review u2)
(define-constant status-approved u3)
(define-constant status-rejected u4)
(define-constant status-awarded u5)
(define-constant status-in-progress u6)
(define-constant status-completed u7)

;; Data Variables
(define-data-var application-counter uint u0)
(define-data-var panel-counter uint u0)
(define-data-var total-funds-available uint u0)
(define-data-var total-funds-awarded uint u0)

;; Data Maps
(define-map applications
  uint
  {
    artist: principal,
    project-title: (string-ascii 100),
    project-description: (string-ascii 500),
    requested-amount: uint,
    status: uint,
    submission-block: uint,
    panel-id: (optional uint),
    total-score: uint,
    reviewer-count: uint
  }
)

(define-map review-panels
  uint
  {
    panel-name: (string-ascii 50),
    created-block: uint,
    active: bool
  }
)

(define-map panel-members
  { panel-id: uint, member: principal }
  { assigned-block: uint, active: bool }
)

(define-map application-reviews
  { application-id: uint, reviewer: principal }
  {
    score: uint,
    review-notes: (string-ascii 200),
    review-block: uint
  }
)

(define-map grant-awards
  uint
  {
    artist: principal,
    awarded-amount: uint,
    award-block: uint,
    disbursed: bool
  }
)

(define-map project-milestones
  { application-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    completed: bool,
    completion-block: (optional uint)
  }
)

(define-map administrator-roles
  principal
  { is-admin: bool, added-block: uint }
)

;; Initialize contract owner as administrator
(map-set administrator-roles contract-owner { is-admin: true, added-block: block-height })

;; Private Functions
(define-private (is-administrator (user principal))
  (default-to false (get is-admin (map-get? administrator-roles user)))
)

(define-private (is-panel-member (panel-id uint) (member principal))
  (default-to false 
    (get active (map-get? panel-members { panel-id: panel-id, member: member }))
  )
)

;; Public Functions

;; Administrator Management
(define-public (add-administrator (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set administrator-roles new-admin { is-admin: true, added-block: block-height }))
  )
)

(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set administrator-roles admin { is-admin: false, added-block: block-height }))
  )
)

;; Fund Management
(define-public (add-program-funds (amount uint))
  (begin
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (var-set total-funds-available (+ (var-get total-funds-available) amount))
    (ok amount)
  )
)

;; Application Management
(define-public (submit-application 
  (project-title (string-ascii 100))
  (project-description (string-ascii 500))
  (requested-amount uint)
)
  (let
    (
      (application-id (+ (var-get application-counter) u1))
    )
    (asserts! (> requested-amount u0) err-invalid-amount)
    (map-set applications application-id
      {
        artist: tx-sender,
        project-title: project-title,
        project-description: project-description,
        requested-amount: requested-amount,
        status: status-submitted,
        submission-block: block-height,
        panel-id: none,
        total-score: u0,
        reviewer-count: u0
      }
    )
    (var-set application-counter application-id)
    (ok application-id)
  )
)

(define-public (update-application-status (application-id uint) (new-status uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (map-set applications application-id (merge application { status: new-status }))
    (ok true)
  )
)

;; Review Panel Management
(define-public (create-review-panel (panel-name (string-ascii 50)))
  (let
    (
      (panel-id (+ (var-get panel-counter) u1))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (map-set review-panels panel-id
      {
        panel-name: panel-name,
        created-block: block-height,
        active: true
      }
    )
    (var-set panel-counter panel-id)
    (ok panel-id)
  )
)

(define-public (add-panel-member (panel-id uint) (member principal))
  (let
    (
      (panel (unwrap! (map-get? review-panels panel-id) err-not-found))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (asserts! (get active panel) err-invalid-status)
    (map-set panel-members { panel-id: panel-id, member: member }
      { assigned-block: block-height, active: true }
    )
    (ok true)
  )
)

(define-public (assign-application-to-panel (application-id uint) (panel-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (panel (unwrap! (map-get? review-panels panel-id) err-not-found))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (asserts! (get active panel) err-invalid-status)
    (map-set applications application-id 
      (merge application { panel-id: (some panel-id), status: status-under-review })
    )
    (ok true)
  )
)

;; Review and Scoring
(define-public (submit-review 
  (application-id uint)
  (score uint)
  (review-notes (string-ascii 200))
)
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (panel-id (unwrap! (get panel-id application) err-invalid-status))
    )
    (asserts! (is-panel-member panel-id tx-sender) err-unauthorized)
    (asserts! (<= score u100) err-invalid-score)
    (asserts! (is-none (map-get? application-reviews { application-id: application-id, reviewer: tx-sender })) err-already-exists)
    
    (map-set application-reviews { application-id: application-id, reviewer: tx-sender }
      {
        score: score,
        review-notes: review-notes,
        review-block: block-height
      }
    )
    
    (map-set applications application-id
      (merge application 
        {
          total-score: (+ (get total-score application) score),
          reviewer-count: (+ (get reviewer-count application) u1)
        }
      )
    )
    (ok true)
  )
)

;; Grant Award Management
(define-public (award-grant (application-id uint) (awarded-amount uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (available-funds (var-get total-funds-available))
      (awarded-funds (var-get total-funds-awarded))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (asserts! (> awarded-amount u0) err-invalid-amount)
    (asserts! (<= awarded-amount available-funds) err-insufficient-funds)
    (asserts! (is-none (map-get? grant-awards application-id)) err-already-awarded)
    
    (map-set grant-awards application-id
      {
        artist: (get artist application),
        awarded-amount: awarded-amount,
        award-block: block-height,
        disbursed: false
      }
    )
    
    (map-set applications application-id (merge application { status: status-awarded }))
    (var-set total-funds-awarded (+ awarded-funds awarded-amount))
    (ok true)
  )
)

(define-public (disburse-grant (application-id uint))
  (let
    (
      (award (unwrap! (map-get? grant-awards application-id) err-not-found))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (asserts! (not (get disbursed award)) err-already-exists)
    
    (map-set grant-awards application-id (merge award { disbursed: true }))
    (ok (get awarded-amount award))
  )
)

;; Project Milestone Tracking
(define-public (add-milestone 
  (application-id uint)
  (milestone-id uint)
  (description (string-ascii 200))
)
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
    )
    (asserts! (or (is-administrator tx-sender) (is-eq tx-sender (get artist application))) err-unauthorized)
    
    (map-set project-milestones { application-id: application-id, milestone-id: milestone-id }
      {
        description: description,
        completed: false,
        completion-block: none
      }
    )
    (ok true)
  )
)

(define-public (complete-milestone (application-id uint) (milestone-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
      (milestone (unwrap! (map-get? project-milestones { application-id: application-id, milestone-id: milestone-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get artist application)) err-unauthorized)
    (asserts! (not (get completed milestone)) err-already-exists)
    
    (map-set project-milestones { application-id: application-id, milestone-id: milestone-id }
      (merge milestone { completed: true, completion-block: (some block-height) })
    )
    (ok true)
  )
)

(define-public (mark-project-completed (application-id uint))
  (let
    (
      (application (unwrap! (map-get? applications application-id) err-not-found))
    )
    (asserts! (is-administrator tx-sender) err-unauthorized)
    (map-set applications application-id (merge application { status: status-completed }))
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-application (application-id uint))
  (ok (map-get? applications application-id))
)

(define-read-only (get-review-panel (panel-id uint))
  (ok (map-get? review-panels panel-id))
)

(define-read-only (get-application-review (application-id uint) (reviewer principal))
  (ok (map-get? application-reviews { application-id: application-id, reviewer: reviewer }))
)

(define-read-only (get-grant-award (application-id uint))
  (ok (map-get? grant-awards application-id))
)

(define-read-only (get-milestone (application-id uint) (milestone-id uint))
  (ok (map-get? project-milestones { application-id: application-id, milestone-id: milestone-id }))
)

(define-read-only (get-total-applications)
  (ok (var-get application-counter))
)

(define-read-only (get-total-panels)
  (ok (var-get panel-counter))
)

(define-read-only (get-available-funds)
  (ok (var-get total-funds-available))
)

(define-read-only (get-awarded-funds)
  (ok (var-get total-funds-awarded))
)

(define-read-only (is-admin (user principal))
  (ok (is-administrator user))
)

(define-read-only (check-panel-membership (panel-id uint) (member principal))
  (ok (is-panel-member panel-id member))
)

(define-read-only (get-average-score (application-id uint))
  (match (map-get? applications application-id)
    application
      (if (> (get reviewer-count application) u0)
        (ok (some (/ (get total-score application) (get reviewer-count application))))
        (ok none)
      )
    (ok none)
  )
)

