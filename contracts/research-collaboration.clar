;; Tokenized Open Research Collaboration Platform
;; A decentralized system for scientific research publication and peer review

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-already-reviewed (err u106))
(define-constant err-not-reviewer (err u107))
(define-constant err-paper-not-published (err u108))
(define-constant err-invalid-score (err u109))
(define-constant err-insufficient-stake (err u110))

;; Token economics constants
(define-constant base-review-reward u1000)
(define-constant base-citation-reward u500)
(define-constant publication-stake-required u5000)
(define-constant max-review-score u100)
(define-constant reputation-multiplier-threshold u1000)

;; Data Variables
(define-data-var paper-id-nonce uint u0)
(define-data-var review-id-nonce uint u0)
(define-data-var total-papers-published uint u0)
(define-data-var total-reviews-submitted uint u0)
(define-data-var platform-active bool true)

;; Data Maps

;; Scientist profiles with credentials and reputation
(define-map scientists
  principal
  {
    registered: bool,
    reputation-score: uint,
    papers-published: uint,
    reviews-completed: uint,
    total-citations: uint,
    token-balance: uint,
    stake-amount: uint,
    join-block: uint
  }
)

;; Research paper registry
(define-map research-papers
  uint
  {
    author: principal,
    title: (string-ascii 256),
    abstract: (string-ascii 1024),
    category: (string-ascii 64),
    publication-block: uint,
    citation-count: uint,
    review-count: uint,
    total-review-score: uint,
    status: (string-ascii 32),
    ipfs-hash: (string-ascii 128)
  }
)

;; Peer review records
(define-map peer-reviews
  uint
  {
    paper-id: uint,
    reviewer: principal,
    quality-score: uint,
    review-text: (string-ascii 512),
    submitted-block: uint,
    tokens-earned: uint,
    validated: bool
  }
)

;; Track which papers each scientist has reviewed
(define-map scientist-paper-reviews
  { scientist: principal, paper-id: uint }
  { reviewed: bool, review-id: uint }
)

;; Paper citations tracking
(define-map paper-citations
  { citing-paper: uint, cited-paper: uint }
  { citation-block: uint }
)

;; Reviewer assignments for papers
(define-map paper-reviewers
  { paper-id: uint, reviewer: principal }
  { assigned: bool, assignment-block: uint }
)

;; Public Functions

;; Register a new scientist on the platform
(define-public (register-scientist (stake-amount uint))
  (let
    (
      (scientist tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (>= stake-amount publication-stake-required) err-insufficient-stake)
    (asserts! (is-none (map-get? scientists scientist)) err-already-exists)
    (map-set scientists scientist
      {
        registered: true,
        reputation-score: u0,
        papers-published: u0,
        reviews-completed: u0,
        total-citations: u0,
        token-balance: stake-amount,
        stake-amount: stake-amount,
        join-block: current-block
      }
    )
    (ok true)
  )
)

;; Publish a new research paper
(define-public (publish-paper 
    (title (string-ascii 256))
    (abstract (string-ascii 1024))
    (category (string-ascii 64))
    (ipfs-hash (string-ascii 128))
  )
  (let
    (
      (author tx-sender)
      (new-paper-id (+ (var-get paper-id-nonce) u1))
      (scientist-data (unwrap! (map-get? scientists author) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (get registered scientist-data) err-unauthorized)
    (asserts! (>= (get token-balance scientist-data) publication-stake-required) err-insufficient-balance)
    
    ;; Create paper record
    (map-set research-papers new-paper-id
      {
        author: author,
        title: title,
        abstract: abstract,
        category: category,
        publication-block: current-block,
        citation-count: u0,
        review-count: u0,
        total-review-score: u0,
        status: "published",
        ipfs-hash: ipfs-hash
      }
    )
    
    ;; Update scientist profile
    (map-set scientists author
      (merge scientist-data
        {
          papers-published: (+ (get papers-published scientist-data) u1),
          token-balance: (- (get token-balance scientist-data) publication-stake-required)
        }
      )
    )
    
    ;; Update counters
    (var-set paper-id-nonce new-paper-id)
    (var-set total-papers-published (+ (var-get total-papers-published) u1))
    
    (ok new-paper-id)
  )
)

;; Submit a peer review for a published paper
(define-public (submit-review
    (paper-id uint)
    (quality-score uint)
    (review-text (string-ascii 512))
  )
  (let
    (
      (reviewer tx-sender)
      (new-review-id (+ (var-get review-id-nonce) u1))
      (paper (unwrap! (map-get? research-papers paper-id) err-not-found))
      (reviewer-data (unwrap! (map-get? scientists reviewer) err-not-found))
      (author-data (unwrap! (map-get? scientists (get author paper)) err-not-found))
      (review-key { scientist: reviewer, paper-id: paper-id })
      (current-block stacks-block-height)
    )
    ;; Validation checks
    (asserts! (get registered reviewer-data) err-unauthorized)
    (asserts! (not (is-eq reviewer (get author paper))) err-unauthorized)
    (asserts! (<= quality-score max-review-score) err-invalid-score)
    (asserts! (is-none (map-get? scientist-paper-reviews review-key)) err-already-reviewed)
    
    ;; Calculate rewards based on quality score and reputation
    (let
      (
        (base-reward base-review-reward)
        (reputation-multiplier (if (>= (get reputation-score reviewer-data) reputation-multiplier-threshold) u2 u1))
        (score-multiplier (/ quality-score u10))
        (total-reward (* (* base-reward reputation-multiplier) score-multiplier))
      )
      
      ;; Create review record
      (map-set peer-reviews new-review-id
        {
          paper-id: paper-id,
          reviewer: reviewer,
          quality-score: quality-score,
          review-text: review-text,
          submitted-block: current-block,
          tokens-earned: total-reward,
          validated: true
        }
      )
      
      ;; Track that this scientist reviewed this paper
      (map-set scientist-paper-reviews review-key
        { reviewed: true, review-id: new-review-id }
      )
      
      ;; Update paper statistics
      (map-set research-papers paper-id
        (merge paper
          {
            review-count: (+ (get review-count paper) u1),
            total-review-score: (+ (get total-review-score paper) quality-score)
          }
        )
      )
      
      ;; Update reviewer profile with rewards
      (map-set scientists reviewer
        (merge reviewer-data
          {
            reviews-completed: (+ (get reviews-completed reviewer-data) u1),
            token-balance: (+ (get token-balance reviewer-data) total-reward),
            reputation-score: (+ (get reputation-score reviewer-data) quality-score)
          }
        )
      )
      
      ;; Update counters
      (var-set review-id-nonce new-review-id)
      (var-set total-reviews-submitted (+ (var-get total-reviews-submitted) u1))
      
      (ok new-review-id)
    )
  )
)

;; Record a citation from one paper to another
(define-public (add-citation (citing-paper-id uint) (cited-paper-id uint))
  (let
    (
      (citing-paper (unwrap! (map-get? research-papers citing-paper-id) err-not-found))
      (cited-paper (unwrap! (map-get? research-papers cited-paper-id) err-not-found))
      (citation-key { citing-paper: citing-paper-id, cited-paper: cited-paper-id })
      (cited-author (get author cited-paper))
      (cited-author-data (unwrap! (map-get? scientists cited-author) err-not-found))
      (current-block stacks-block-height)
    )
    ;; Ensure the caller is the author of the citing paper
    (asserts! (is-eq tx-sender (get author citing-paper)) err-unauthorized)
    ;; Check citation doesn't already exist
    (asserts! (is-none (map-get? paper-citations citation-key)) err-already-exists)
    
    ;; Record the citation
    (map-set paper-citations citation-key
      { citation-block: current-block }
    )
    
    ;; Update cited paper statistics
    (map-set research-papers cited-paper-id
      (merge cited-paper
        { citation-count: (+ (get citation-count cited-paper) u1) }
      )
    )
    
    ;; Reward the cited author
    (map-set scientists cited-author
      (merge cited-author-data
        {
          total-citations: (+ (get total-citations cited-author-data) u1),
          token-balance: (+ (get token-balance cited-author-data) base-citation-reward),
          reputation-score: (+ (get reputation-score cited-author-data) u50)
        }
      )
    )
    
    (ok true)
  )
)

;; Assign a reviewer to a paper
(define-public (assign-reviewer (paper-id uint) (reviewer principal))
  (let
    (
      (paper (unwrap! (map-get? research-papers paper-id) err-not-found))
      (reviewer-data (unwrap! (map-get? scientists reviewer) err-not-found))
      (assignment-key { paper-id: paper-id, reviewer: reviewer })
      (current-block stacks-block-height)
    )
    ;; Only paper author can assign reviewers
    (asserts! (is-eq tx-sender (get author paper)) err-unauthorized)
    (asserts! (get registered reviewer-data) err-not-found)
    (asserts! (not (is-eq reviewer (get author paper))) err-invalid-input)
    
    (map-set paper-reviewers assignment-key
      {
        assigned: true,
        assignment-block: current-block
      }
    )
    
    (ok true)
  )
)

;; Withdraw tokens from balance
(define-public (withdraw-tokens (amount uint))
  (let
    (
      (scientist tx-sender)
      (scientist-data (unwrap! (map-get? scientists scientist) err-not-found))
      (available-balance (- (get token-balance scientist-data) (get stake-amount scientist-data)))
    )
    (asserts! (>= available-balance amount) err-insufficient-balance)
    
    (map-set scientists scientist
      (merge scientist-data
        { token-balance: (- (get token-balance scientist-data) amount) }
      )
    )
    
    (ok amount)
  )
)

;; Read-only functions

;; Get scientist profile information
(define-read-only (get-scientist-profile (scientist principal))
  (map-get? scientists scientist)
)

;; Get research paper details
(define-read-only (get-paper-details (paper-id uint))
  (map-get? research-papers paper-id)
)

;; Get review details
(define-read-only (get-review-details (review-id uint))
  (map-get? peer-reviews review-id)
)

;; Check if a scientist has reviewed a specific paper
(define-read-only (has-reviewed-paper (scientist principal) (paper-id uint))
  (map-get? scientist-paper-reviews { scientist: scientist, paper-id: paper-id })
)

;; Check if a citation exists
(define-read-only (get-citation (citing-paper uint) (cited-paper uint))
  (map-get? paper-citations { citing-paper: citing-paper, cited-paper: cited-paper })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-papers: (var-get total-papers-published),
    total-reviews: (var-get total-reviews-submitted),
    platform-active: (var-get platform-active)
  })
)

;; Calculate average review score for a paper
(define-read-only (get-average-review-score (paper-id uint))
  (let
    (
      (paper (unwrap! (map-get? research-papers paper-id) err-not-found))
      (review-count (get review-count paper))
      (total-score (get total-review-score paper))
    )
    (if (> review-count u0)
      (ok (/ total-score review-count))
      (ok u0)
    )
  )
)

;; Get scientist's token balance
(define-read-only (get-token-balance (scientist principal))
  (let
    (
      (scientist-data (unwrap! (map-get? scientists scientist) err-not-found))
    )
    (ok (get token-balance scientist-data))
  )
)

;; Get total papers by author
(define-read-only (get-author-paper-count (author principal))
  (let
    (
      (author-data (unwrap! (map-get? scientists author) err-not-found))
    )
    (ok (get papers-published author-data))
  )
)

;; Get reviewer assignment status
(define-read-only (is-assigned-reviewer (paper-id uint) (reviewer principal))
  (map-get? paper-reviewers { paper-id: paper-id, reviewer: reviewer })
)

;; Check if scientist is registered
(define-read-only (is-scientist-registered (scientist principal))
  (match (map-get? scientists scientist)
    scientist-data (ok (get registered scientist-data))
    (ok false)
  )
)

;; title: research-collaboration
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

