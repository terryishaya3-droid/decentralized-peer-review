;; Decentralized Academic Peer Review System
;; A blockchain-based platform for transparent, incentivized research paper evaluation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-stake (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-deadline-passed (err u106))
(define-constant err-already-reviewed (err u107))
(define-constant err-invalid-score (err u108))
(define-constant err-insufficient-reputation (err u109))
(define-constant err-max-reviews-reached (err u110))
(define-constant err-review-period-active (err u111))
(define-constant err-not-reviewer (err u112))

;; Data Variables
(define-data-var paper-counter uint u0)
(define-data-var review-counter uint u0)
(define-data-var minimum-paper-stake uint u1000)
(define-data-var review-reward uint u500)
(define-data-var review-period-blocks uint u4320) ;; approximately 30 days
(define-data-var minimum-reviewer-reputation uint u100)
(define-data-var maximum-reviews-per-paper uint u5)

;; Paper Status Types
(define-constant status-submitted u1)
(define-constant status-under-review u2)
(define-constant status-accepted u3)
(define-constant status-rejected u4)
(define-constant status-revision-required u5)

;; Data Maps
(define-map papers
  { paper-id: uint }
  {
    author: principal,
    title: (string-ascii 256),
    abstract-hash: (buff 32),
    submission-block: uint,
    deadline-block: uint,
    status: uint,
    stake-amount: uint,
    total-reviews: uint,
    average-score: uint,
    accepted-reviews: uint,
    rejected-reviews: uint
  }
)

(define-map reviews
  { review-id: uint }
  {
    paper-id: uint,
    reviewer: principal,
    methodology-score: uint,
    contribution-score: uint,
    presentation-score: uint,
    reproducibility-score: uint,
    overall-score: uint,
    review-hash: (buff 32),
    submission-block: uint,
    reward-claimed: bool
  }
)

(define-map paper-reviewers
  { paper-id: uint, reviewer: principal }
  { review-id: uint, has-reviewed: bool }
)

(define-map author-stats
  { author: principal }
  {
    total-papers: uint,
    accepted-papers: uint,
    rejected-papers: uint,
    reputation-score: uint,
    total-stake-deposited: uint
  }
)

(define-map reviewer-stats
  { reviewer: principal }
  {
    total-reviews: uint,
    completed-reviews: uint,
    reputation-score: uint,
    total-rewards-earned: uint,
    registered-block: uint
  }
)

(define-map reviewer-expertise
  { reviewer: principal, expertise: (string-ascii 64) }
  { active: bool }
)

;; Private Functions

(define-private (calculate-average-score (methodology uint) (contribution uint) (presentation uint) (reproducibility uint))
  (/ (+ (+ methodology contribution) (+ presentation reproducibility)) u4)
)

(define-private (is-valid-score (score uint))
  (and (>= score u1) (<= score u10))
)

(define-private (update-author-reputation (author principal) (points-change int))
  (let
    (
      (current-stats (default-to 
        { total-papers: u0, accepted-papers: u0, rejected-papers: u0, reputation-score: u0, total-stake-deposited: u0 }
        (map-get? author-stats { author: author })
      ))
      (current-reputation (get reputation-score current-stats))
      (new-reputation (if (< points-change 0)
        (if (>= current-reputation (to-uint (* points-change -1)))
          (- current-reputation (to-uint (* points-change -1)))
          u0
        )
        (+ current-reputation (to-uint points-change))
      ))
    )
    (map-set author-stats
      { author: author }
      (merge current-stats { reputation-score: new-reputation })
    )
  )
)

(define-private (update-reviewer-reputation (reviewer principal) (points-change int))
  (let
    (
      (current-stats (default-to 
        { total-reviews: u0, completed-reviews: u0, reputation-score: u100, total-rewards-earned: u0, registered-block: u0 }
        (map-get? reviewer-stats { reviewer: reviewer })
      ))
      (current-reputation (get reputation-score current-stats))
      (new-reputation (if (< points-change 0)
        (if (>= current-reputation (to-uint (* points-change -1)))
          (- current-reputation (to-uint (* points-change -1)))
          u0
        )
        (+ current-reputation (to-uint points-change))
      ))
    )
    (map-set reviewer-stats
      { reviewer: reviewer }
      (merge current-stats { reputation-score: new-reputation })
    )
  )
)

;; Read-Only Functions

(define-read-only (get-paper (paper-id uint))
  (ok (map-get? papers { paper-id: paper-id }))
)

(define-read-only (get-review (review-id uint))
  (ok (map-get? reviews { review-id: review-id }))
)

(define-read-only (get-author-stats (author principal))
  (ok (map-get? author-stats { author: author }))
)

(define-read-only (get-reviewer-stats (reviewer principal))
  (ok (map-get? reviewer-stats { reviewer: reviewer }))
)

(define-read-only (get-paper-reviewer-status (paper-id uint) (reviewer principal))
  (ok (map-get? paper-reviewers { paper-id: paper-id, reviewer: reviewer }))
)

(define-read-only (get-minimum-stake)
  (ok (var-get minimum-paper-stake))
)

(define-read-only (get-review-reward)
  (ok (var-get review-reward))
)

(define-read-only (get-paper-counter)
  (ok (var-get paper-counter))
)

(define-read-only (get-review-counter)
  (ok (var-get review-counter))
)

(define-read-only (can-finalize-paper (paper-id uint) (current-height uint))
  (match (map-get? papers { paper-id: paper-id })
    paper-data
      (ok (and 
        (>= current-height (get deadline-block paper-data))
        (is-eq (get status paper-data) status-under-review)
      ))
    (err err-not-found)
  )
)

;; Public Functions

(define-public (register-as-reviewer (expertise (string-ascii 64)))
  (let
    (
      (registration-height burn-block-height)
      (current-stats (default-to
        { total-reviews: u0, completed-reviews: u0, reputation-score: u100, total-rewards-earned: u0, registered-block: registration-height }
        (map-get? reviewer-stats { reviewer: tx-sender })
      ))
    )
    (map-set reviewer-stats
      { reviewer: tx-sender }
      current-stats
    )
    (map-set reviewer-expertise
      { reviewer: tx-sender, expertise: expertise }
      { active: true }
    )
    (ok true)
  )
)

(define-public (submit-paper (title (string-ascii 256)) (abstract-hash (buff 32)) (stake-amount uint))
  (let
    (
      (paper-id (+ (var-get paper-counter) u1))
      (current-height burn-block-height)
      (deadline (+ current-height (var-get review-period-blocks)))
      (min-stake (var-get minimum-paper-stake))
      (current-author-stats (default-to
        { total-papers: u0, accepted-papers: u0, rejected-papers: u0, reputation-score: u0, total-stake-deposited: u0 }
        (map-get? author-stats { author: tx-sender })
      ))
    )
    (asserts! (>= stake-amount min-stake) err-insufficient-stake)
    (map-set papers
      { paper-id: paper-id }
      {
        author: tx-sender,
        title: title,
        abstract-hash: abstract-hash,
        submission-block: current-height,
        deadline-block: deadline,
        status: status-submitted,
        stake-amount: stake-amount,
        total-reviews: u0,
        average-score: u0,
        accepted-reviews: u0,
        rejected-reviews: u0
      }
    )
    (map-set author-stats
      { author: tx-sender }
      (merge current-author-stats {
        total-papers: (+ (get total-papers current-author-stats) u1),
        total-stake-deposited: (+ (get total-stake-deposited current-author-stats) stake-amount)
      })
    )
    (var-set paper-counter paper-id)
    (ok paper-id)
  )
)

(define-public (accept-review-assignment (paper-id uint))
  (let
    (
      (paper-data (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
      (reviewer-data (map-get? reviewer-stats { reviewer: tx-sender }))
      (existing-assignment (map-get? paper-reviewers { paper-id: paper-id, reviewer: tx-sender }))
      (review-id (+ (var-get review-counter) u1))
      (current-height burn-block-height)
    )
    (asserts! (is-some reviewer-data) err-unauthorized)
    (asserts! (>= (get reputation-score (unwrap-panic reviewer-data)) (var-get minimum-reviewer-reputation)) err-insufficient-reputation)
    (asserts! (is-none existing-assignment) err-already-exists)
    (asserts! (or (is-eq (get status paper-data) status-submitted) (is-eq (get status paper-data) status-under-review)) err-invalid-status)
    (asserts! (< current-height (get deadline-block paper-data)) err-deadline-passed)
    (asserts! (< (get total-reviews paper-data) (var-get maximum-reviews-per-paper)) err-max-reviews-reached)
    (map-set paper-reviewers
      { paper-id: paper-id, reviewer: tx-sender }
      { review-id: review-id, has-reviewed: false }
    )
    (map-set papers
      { paper-id: paper-id }
      (merge paper-data { status: status-under-review })
    )
    (var-set review-counter review-id)
    (ok review-id)
  )
)

(define-public (submit-review 
    (paper-id uint)
    (methodology-score uint)
    (contribution-score uint)
    (presentation-score uint)
    (reproducibility-score uint)
    (review-hash (buff 32))
  )
  (let
    (
      (paper-data (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
      (assignment (unwrap! (map-get? paper-reviewers { paper-id: paper-id, reviewer: tx-sender }) err-not-reviewer))
      (review-id (get review-id assignment))
      (overall (calculate-average-score methodology-score contribution-score presentation-score reproducibility-score))
      (reviewer-data (unwrap! (map-get? reviewer-stats { reviewer: tx-sender }) err-unauthorized))
      (current-total-reviews (get total-reviews paper-data))
      (current-avg-score (get average-score paper-data))
      (new-total-reviews (+ current-total-reviews u1))
      (new-avg-score (/ (+ (* current-avg-score current-total-reviews) overall) new-total-reviews))
      (new-accepted (if (>= overall u7) (+ (get accepted-reviews paper-data) u1) (get accepted-reviews paper-data)))
      (new-rejected (if (< overall u7) (+ (get rejected-reviews paper-data) u1) (get rejected-reviews paper-data)))
      (current-height burn-block-height)
    )
    (asserts! (not (get has-reviewed assignment)) err-already-reviewed)
    (asserts! (< current-height (get deadline-block paper-data)) err-deadline-passed)
    (asserts! (is-eq (get status paper-data) status-under-review) err-invalid-status)
    (asserts! (is-valid-score methodology-score) err-invalid-score)
    (asserts! (is-valid-score contribution-score) err-invalid-score)
    (asserts! (is-valid-score presentation-score) err-invalid-score)
    (asserts! (is-valid-score reproducibility-score) err-invalid-score)
    (map-set reviews
      { review-id: review-id }
      {
        paper-id: paper-id,
        reviewer: tx-sender,
        methodology-score: methodology-score,
        contribution-score: contribution-score,
        presentation-score: presentation-score,
        reproducibility-score: reproducibility-score,
        overall-score: overall,
        review-hash: review-hash,
        submission-block: current-height,
        reward-claimed: false
      }
    )
    (map-set paper-reviewers
      { paper-id: paper-id, reviewer: tx-sender }
      (merge assignment { has-reviewed: true })
    )
    (map-set papers
      { paper-id: paper-id }
      (merge paper-data {
        total-reviews: new-total-reviews,
        average-score: new-avg-score,
        accepted-reviews: new-accepted,
        rejected-reviews: new-rejected
      })
    )
    (map-set reviewer-stats
      { reviewer: tx-sender }
      (merge reviewer-data {
        completed-reviews: (+ (get completed-reviews reviewer-data) u1)
      })
    )
    (update-reviewer-reputation tx-sender 10)
    (ok true)
  )
)

(define-public (claim-review-reward (review-id uint))
  (let
    (
      (review-data (unwrap! (map-get? reviews { review-id: review-id }) err-not-found))
      (reviewer-data (unwrap! (map-get? reviewer-stats { reviewer: tx-sender }) err-unauthorized))
      (reward (var-get review-reward))
    )
    (asserts! (is-eq (get reviewer review-data) tx-sender) err-unauthorized)
    (asserts! (not (get reward-claimed review-data)) err-already-exists)
    (map-set reviews
      { review-id: review-id }
      (merge review-data { reward-claimed: true })
    )
    (map-set reviewer-stats
      { reviewer: tx-sender }
      (merge reviewer-data {
        total-rewards-earned: (+ (get total-rewards-earned reviewer-data) reward)
      })
    )
    (ok reward)
  )
)

(define-public (finalize-paper (paper-id uint))
  (let
    (
      (paper-data (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
      (author-data (unwrap! (map-get? author-stats { author: (get author paper-data) }) err-not-found))
      (avg-score (get average-score paper-data))
      (total-reviews (get total-reviews paper-data))
      (accepted-count (get accepted-reviews paper-data))
      (rejected-count (get rejected-reviews paper-data))
      (final-status (if (> accepted-count rejected-count) status-accepted status-rejected))
      (reputation-change (if (is-eq final-status status-accepted) 50 -20))
      (current-height burn-block-height)
    )
    (asserts! (>= current-height (get deadline-block paper-data)) err-review-period-active)
    (asserts! (is-eq (get status paper-data) status-under-review) err-invalid-status)
    (asserts! (> total-reviews u0) err-not-found)
    (map-set papers
      { paper-id: paper-id }
      (merge paper-data { status: final-status })
    )
    (if (is-eq final-status status-accepted)
      (map-set author-stats
        { author: (get author paper-data) }
        (merge author-data {
          accepted-papers: (+ (get accepted-papers author-data) u1)
        })
      )
      (map-set author-stats
        { author: (get author paper-data) }
        (merge author-data {
          rejected-papers: (+ (get rejected-papers author-data) u1)
        })
      )
    )
    (update-author-reputation (get author paper-data) reputation-change)
    (ok final-status)
  )
)

(define-public (update-paper-status (paper-id uint) (new-status uint))
  (let
    (
      (paper-data (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set papers
      { paper-id: paper-id }
      (merge paper-data { status: new-status })
    )
    (ok true)
  )
)

(define-public (set-minimum-stake (new-stake uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set minimum-paper-stake new-stake)
    (ok true)
  )
)

(define-public (set-review-reward (new-reward uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set review-reward new-reward)
    (ok true)
  )
)

(define-public (set-review-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set review-period-blocks new-period)
    (ok true)
  )
)

(define-public (set-minimum-reviewer-reputation (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set minimum-reviewer-reputation new-minimum)
    (ok true)
  )
)

(define-public (set-maximum-reviews (new-maximum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set maximum-reviews-per-paper new-maximum)
    (ok true)
  )
)

;; title: academic-review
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

