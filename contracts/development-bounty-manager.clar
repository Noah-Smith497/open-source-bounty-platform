;; title: development-bounty-manager
;; version: 1.0.0
;; summary: Open-source bounty platform with milestone payments and reputation
;; description: Manages bounty creation, developer applications, milestone tracking,
;;              code review integration, and contributor reputation systems

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-BOUNTY-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-APPLIED (err u102))
(define-constant ERR-NOT-ASSIGNED (err u103))
(define-constant ERR-MILESTONE-NOT-FOUND (err u104))
(define-constant ERR-ALREADY-COMPLETED (err u105))
(define-constant ERR-INVALID-STATUS (err u106))
(define-constant ERR-INSUFFICIENT-FUNDS (err u107))
(define-constant ERR-INVALID-AMOUNT (err u108))
(define-constant ERR-APPLICATION-NOT-FOUND (err u109))
(define-constant ERR-BOUNTY-CLOSED (err u110))

;; Bounty status
(define-constant STATUS-OPEN u1)
(define-constant STATUS-ASSIGNED u2)
(define-constant STATUS-IN-PROGRESS u3)
(define-constant STATUS-UNDER-REVIEW u4)
(define-constant STATUS-COMPLETED u5)
(define-constant STATUS-CANCELLED u6)

;; Application status
(define-constant APP-PENDING u0)
(define-constant APP-ACCEPTED u1)
(define-constant APP-REJECTED u2)

;; Skill levels
(define-constant SKILL-BEGINNER u1)
(define-constant SKILL-INTERMEDIATE u2)
(define-constant SKILL-ADVANCED u3)
(define-constant SKILL-EXPERT u4)

;; data vars
(define-data-var bounty-counter uint u0)
(define-data-var milestone-counter uint u0)
(define-data-var application-counter uint u0)
(define-data-var total-bounties-paid uint u0)

;; data maps
(define-map bounties
  { bounty-id: uint }
  {
    project-owner: principal,
    title: (string-utf8 100),
    description: (string-utf8 500),
    reward: uint,
    skill-level: uint,
    technology-tags: (string-utf8 200),
    assigned-dev: (optional principal),
    status: uint,
    milestone-count: uint,
    completed-milestones: uint,
    created-at: uint,
    deadline: uint
  }
)

(define-map milestones
  { milestone-id: uint }
  {
    bounty-id: uint,
    description: (string-utf8 300),
    payment-percentage: uint,
    completed: bool,
    reviewed: bool,
    code-hash: (optional (buff 32)),
    completed-at: uint
  }
)

(define-map applications
  { application-id: uint }
  {
    bounty-id: uint,
    developer: principal,
    proposal: (string-utf8 500),
    estimated-duration: uint,
    portfolio-hash: (buff 32),
    status: uint,
    applied-at: uint
  }
)

(define-map developer-reputation
  { developer: principal }
  {
    completed-bounties: uint,
    total-earned: uint,
    average-rating: uint,
    on-time-completion: uint,
    failed-bounties: uint
  }
)

(define-map bounty-applications
  { bounty-id: uint, developer: principal }
  { application-id: uint }
)

(define-map milestone-payments
  { milestone-id: uint }
  { amount: uint, paid: bool }
)

(define-map reviewers
  { reviewer: principal }
  { authorized: bool, reviews-completed: uint }
)

;; private functions
(define-private (is-bounty-owner (bounty-id uint) (caller principal))
  (let ((bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) false)))
    (is-eq caller (get project-owner bounty))
  )
)

(define-private (is-assigned-developer (bounty-id uint) (caller principal))
  (let ((bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) false)))
    (match (get assigned-dev bounty)
      dev (is-eq caller dev)
      false
    )
  )
)

(define-private (is-reviewer (caller principal))
  (default-to false (get authorized (map-get? reviewers { reviewer: caller })))
)

(define-private (calculate-milestone-payment (reward uint) (percentage uint))
  (/ (* reward percentage) u100)
)

;; public functions
(define-public (create-bounty
  (title (string-utf8 100))
  (description (string-utf8 500))
  (reward uint)
  (skill-level uint)
  (technology-tags (string-utf8 200))
  (deadline uint)
)
  (let (
    (bounty-id (+ (var-get bounty-counter) u1))
  )
    (asserts! (> reward u0) ERR-INVALID-AMOUNT)
    (asserts! (<= skill-level SKILL-EXPERT) ERR-INVALID-STATUS)
    (asserts! (> deadline stacks-block-height) ERR-INVALID-STATUS)
    
    ;; In production, escrow reward amount here
    
    (map-set bounties
      { bounty-id: bounty-id }
      {
        project-owner: tx-sender,
        title: title,
        description: description,
        reward: reward,
        skill-level: skill-level,
        technology-tags: technology-tags,
        assigned-dev: none,
        status: STATUS-OPEN,
        milestone-count: u0,
        completed-milestones: u0,
        created-at: stacks-block-height,
        deadline: deadline
      }
    )
    
    (var-set bounty-counter bounty-id)
    (ok bounty-id)
  )
)

(define-public (add-milestone
  (bounty-id uint)
  (description (string-utf8 300))
  (payment-percentage uint)
)
  (let (
    (bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) ERR-BOUNTY-NOT-FOUND))
    (milestone-id (+ (var-get milestone-counter) u1))
  )
    (asserts! (is-bounty-owner bounty-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status bounty) STATUS-OPEN) ERR-BOUNTY-CLOSED)
    (asserts! (<= payment-percentage u100) ERR-INVALID-AMOUNT)
    
    (map-set milestones
      { milestone-id: milestone-id }
      {
        bounty-id: bounty-id,
        description: description,
        payment-percentage: payment-percentage,
        completed: false,
        reviewed: false,
        code-hash: none,
        completed-at: u0
      }
    )
    
    (map-set milestone-payments
      { milestone-id: milestone-id }
      { amount: (calculate-milestone-payment (get reward bounty) payment-percentage), paid: false }
    )
    
    (map-set bounties
      { bounty-id: bounty-id }
      (merge bounty { milestone-count: (+ (get milestone-count bounty) u1) })
    )
    
    (var-set milestone-counter milestone-id)
    (ok milestone-id)
  )
)

(define-public (apply-for-bounty
  (bounty-id uint)
  (proposal (string-utf8 500))
  (estimated-duration uint)
  (portfolio-hash (buff 32))
)
  (let (
    (bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) ERR-BOUNTY-NOT-FOUND))
    (existing (map-get? bounty-applications { bounty-id: bounty-id, developer: tx-sender }))
    (application-id (+ (var-get application-counter) u1))
  )
    (asserts! (is-none existing) ERR-ALREADY-APPLIED)
    (asserts! (is-eq (get status bounty) STATUS-OPEN) ERR-BOUNTY-CLOSED)
    (asserts! (> estimated-duration u0) ERR-INVALID-AMOUNT)
    
    (map-set applications
      { application-id: application-id }
      {
        bounty-id: bounty-id,
        developer: tx-sender,
        proposal: proposal,
        estimated-duration: estimated-duration,
        portfolio-hash: portfolio-hash,
        status: APP-PENDING,
        applied-at: stacks-block-height
      }
    )
    
    (map-set bounty-applications
      { bounty-id: bounty-id, developer: tx-sender }
      { application-id: application-id }
    )
    
    (var-set application-counter application-id)
    (ok application-id)
  )
)

(define-public (accept-application (application-id uint))
  (let (
    (application (unwrap! (map-get? applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
    (bounty (unwrap! (map-get? bounties { bounty-id: (get bounty-id application) }) ERR-BOUNTY-NOT-FOUND))
  )
    (asserts! (is-bounty-owner (get bounty-id application) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status bounty) STATUS-OPEN) ERR-BOUNTY-CLOSED)
    (asserts! (is-eq (get status application) APP-PENDING) ERR-INVALID-STATUS)
    
    (map-set applications
      { application-id: application-id }
      (merge application { status: APP-ACCEPTED })
    )
    
    (map-set bounties
      { bounty-id: (get bounty-id application) }
      (merge bounty {
        assigned-dev: (some (get developer application)),
        status: STATUS-ASSIGNED
      })
    )
    
    (ok true)
  )
)

(define-public (start-work (bounty-id uint))
  (let (
    (bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) ERR-BOUNTY-NOT-FOUND))
  )
    (asserts! (is-assigned-developer bounty-id tx-sender) ERR-NOT-ASSIGNED)
    (asserts! (is-eq (get status bounty) STATUS-ASSIGNED) ERR-INVALID-STATUS)
    
    (map-set bounties
      { bounty-id: bounty-id }
      (merge bounty { status: STATUS-IN-PROGRESS })
    )
    
    (ok true)
  )
)

(define-public (submit-milestone
  (milestone-id uint)
  (code-hash (buff 32))
)
  (let (
    (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
    (bounty (unwrap! (map-get? bounties { bounty-id: (get bounty-id milestone) }) ERR-BOUNTY-NOT-FOUND))
  )
    (asserts! (is-assigned-developer (get bounty-id milestone) tx-sender) ERR-NOT-ASSIGNED)
    (asserts! (not (get completed milestone)) ERR-ALREADY-COMPLETED)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone {
        completed: true,
        code-hash: (some code-hash),
        completed-at: stacks-block-height
      })
    )
    
    (map-set bounties
      { bounty-id: (get bounty-id milestone) }
      (merge bounty {
        status: STATUS-UNDER-REVIEW,
        completed-milestones: (+ (get completed-milestones bounty) u1)
      })
    )
    
    (ok true)
  )
)

(define-public (approve-milestone (milestone-id uint))
  (let (
    (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
    (bounty (unwrap! (map-get? bounties { bounty-id: (get bounty-id milestone) }) ERR-BOUNTY-NOT-FOUND))
    (payment (unwrap! (map-get? milestone-payments { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
    (dev (unwrap! (get assigned-dev bounty) ERR-NOT-ASSIGNED))
  )
    (asserts! (or (is-bounty-owner (get bounty-id milestone) tx-sender) (is-reviewer tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (get completed milestone) ERR-INVALID-STATUS)
    (asserts! (not (get reviewed milestone)) ERR-ALREADY-COMPLETED)
    (asserts! (not (get paid payment)) ERR-ALREADY-COMPLETED)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone { reviewed: true })
    )
    
    (map-set milestone-payments
      { milestone-id: milestone-id }
      (merge payment { paid: true })
    )
    
    ;; In production, transfer payment here
    
    (let ((dev-rep (default-to { completed-bounties: u0, total-earned: u0, average-rating: u0, on-time-completion: u0, failed-bounties: u0 } (map-get? developer-reputation { developer: dev }))))
      (map-set developer-reputation
        { developer: dev }
        (merge dev-rep { total-earned: (+ (get total-earned dev-rep) (get amount payment)) })
      )
    )
    
    (if (is-eq (get completed-milestones bounty) (get milestone-count bounty))
      (begin
        (map-set bounties
          { bounty-id: (get bounty-id milestone) }
          (merge bounty { status: STATUS-COMPLETED })
        )
        
        (let ((dev-rep (default-to { completed-bounties: u0, total-earned: u0, average-rating: u0, on-time-completion: u0, failed-bounties: u0 } (map-get? developer-reputation { developer: dev }))))
          (map-set developer-reputation
            { developer: dev }
            (merge dev-rep {
              completed-bounties: (+ (get completed-bounties dev-rep) u1),
              on-time-completion: (if (< stacks-block-height (get deadline bounty)) (+ (get on-time-completion dev-rep) u1) (get on-time-completion dev-rep))
            })
          )
        )
        
        (var-set total-bounties-paid (+ (var-get total-bounties-paid) u1))
        (ok true)
      )
      (begin
        (map-set bounties
          { bounty-id: (get bounty-id milestone) }
          (merge bounty { status: STATUS-IN-PROGRESS })
        )
        (ok true)
      )
    )
  )
)

(define-public (cancel-bounty (bounty-id uint))
  (let (
    (bounty (unwrap! (map-get? bounties { bounty-id: bounty-id }) ERR-BOUNTY-NOT-FOUND))
  )
    (asserts! (is-bounty-owner bounty-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get status bounty) STATUS-OPEN) (is-eq (get status bounty) STATUS-ASSIGNED)) ERR-INVALID-STATUS)
    
    (map-set bounties
      { bounty-id: bounty-id }
      (merge bounty { status: STATUS-CANCELLED })
    )
    
    ;; In production, refund escrowed funds
    
    (ok true)
  )
)

(define-public (add-reviewer (reviewer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set reviewers
      { reviewer: reviewer }
      { authorized: true, reviews-completed: u0 }
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-bounty (bounty-id uint))
  (ok (map-get? bounties { bounty-id: bounty-id }))
)

(define-read-only (get-milestone (milestone-id uint))
  (ok (map-get? milestones { milestone-id: milestone-id }))
)

(define-read-only (get-application (application-id uint))
  (ok (map-get? applications { application-id: application-id }))
)

(define-read-only (get-developer-reputation (developer principal))
  (ok (map-get? developer-reputation { developer: developer }))
)

(define-read-only (get-bounty-count)
  (ok (var-get bounty-counter))
)

(define-read-only (get-total-bounties-paid)
  (ok (var-get total-bounties-paid))
)

(define-read-only (get-milestone-payment (milestone-id uint))
  (ok (map-get? milestone-payments { milestone-id: milestone-id }))
)

(define-read-only (has-applied (bounty-id uint) (developer principal))
  (ok (is-some (map-get? bounty-applications { bounty-id: bounty-id, developer: developer })))
)

(define-read-only (is-authorized-reviewer (reviewer principal))
  (ok (is-reviewer reviewer))
)

