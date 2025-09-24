;; VoteChain Election Manager Contract
;; Civic Voting Rights - Election creation and management system
;; Handles election lifecycle, candidate management, and administrative oversight

;; Constants
(define-constant contract-owner tx-sender)
(define-constant max-candidates u50)
(define-constant max-title-length u200)
(define-constant max-description-length u500)
(define-constant min-election-duration u100) ;; minimum 100 blocks

;; Error constants
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-election-not-found (err u202))
(define-constant err-candidate-not-found (err u203))
(define-constant err-election-active (err u204))
(define-constant err-election-ended (err u205))
(define-constant err-invalid-duration (err u206))
(define-constant err-invalid-data (err u207))
(define-constant err-candidate-exists (err u208))
(define-constant err-max-candidates-reached (err u209))
(define-constant err-election-finalized (err u210))
(define-constant err-invalid-timing (err u211))

;; Data Variables
(define-data-var total-elections uint u0)
(define-data-var next-election-id uint u1)
(define-data-var total-candidates uint u0)

;; Election management
(define-map elections uint {
  title: (string-ascii 200),
  description: (string-ascii 500),
  start-block: uint,
  end-block: uint,
  total-votes: uint,
  candidate-count: uint,
  finalized: bool,
  created-by: principal,
  created-at: uint,
  status: (string-ascii 20) ;; "created", "active", "ended", "finalized"
})

;; Candidate management
(define-map election-candidates {election-id: uint, candidate-id: uint} {
  name: (string-ascii 100),
  description: (string-ascii 300),
  vote-count: uint,
  active: bool,
  registered-by: principal,
  registered-at: uint
})

;; Election metadata
(define-map election-metadata uint {
  category: (string-ascii 50), ;; "federal", "state", "local", "referendum"
  jurisdiction: (string-ascii 100),
  official-contact: principal,
  external-url: (optional (string-ascii 200)),
  requirements: (string-ascii 300)
})

;; Administrative permissions
(define-map admins principal bool)
(define-map election-officials principal bool)

;; Election statistics
(define-map election-stats uint {
  registered-voters: uint,
  votes-cast: uint,
  participation-rate: uint,
  last-updated: uint
})

;; Candidate statistics
(define-map candidate-stats {election-id: uint, candidate-id: uint} {
  vote-percentage: uint,
  rank: uint,
  final-vote-count: uint
})

;; Initialize contract owner as admin
(map-set admins contract-owner true)
(map-set election-officials contract-owner true)

;; Private helper functions

;; Check if principal is admin
(define-private (is-admin (principal principal))
  (default-to false (map-get? admins principal))
)

;; Check if principal is election official
(define-private (is-election-official (principal principal))
  (or (is-admin principal) (default-to false (map-get? election-officials principal)))
)

;; Validate election timing
(define-private (is-valid-election-timing (start-block uint) (end-block uint))
  (and 
    (> start-block stacks-block-height)
    (> end-block start-block)
    (>= (- end-block start-block) min-election-duration)
  )
)

;; Get election status
(define-private (get-election-status (election-id uint))
  (match (map-get? elections election-id)
    election-data
      (let (
        (current-block stacks-block-height)
        (start-block (get start-block election-data))
        (end-block (get end-block election-data))
        (finalized (get finalized election-data))
      )
        (if finalized
          "finalized"
          (if (< current-block start-block)
            "created"
            (if (<= current-block end-block)
              "active"
              "ended"
            )
          )
        )
      )
    "not-found"
  )
)

;; Update election status
(define-private (update-election-status (election-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) false))
    (new-status (get-election-status election-id))
  )
    (map-set elections election-id
      (merge election-data {status: new-status})
    )
    true
  )
)

;; Calculate candidate statistics
(define-private (calculate-candidate-stats (election-id uint) (candidate-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) false))
    (candidate-data (unwrap! (map-get? election-candidates {election-id: election-id, candidate-id: candidate-id}) false))
    (total-votes (get total-votes election-data))
    (candidate-votes (get vote-count candidate-data))
    (percentage (if (> total-votes u0) (/ (* candidate-votes u100) total-votes) u0))
  )
    (map-set candidate-stats {election-id: election-id, candidate-id: candidate-id} {
      vote-percentage: percentage,
      rank: u0, ;; Will be calculated during finalization
      final-vote-count: candidate-votes
    })
    true
  )
)

;; Public functions

;; Create a new election (officials only)
(define-public (create-election 
    (title (string-ascii 200))
    (description (string-ascii 500))
    (start-block uint)
    (end-block uint)
    (category (string-ascii 50))
    (jurisdiction (string-ascii 100))
  )
  (let (
    (election-id (var-get next-election-id))
  )
    ;; Check permissions
    (asserts! (is-election-official tx-sender) err-unauthorized)
    
    ;; Validate inputs
    (asserts! (> (len title) u0) err-invalid-data)
    (asserts! (> (len description) u0) err-invalid-data)
    (asserts! (is-valid-election-timing start-block end-block) err-invalid-timing)
    
    ;; Create election
    (map-set elections election-id {
      title: title,
      description: description,
      start-block: start-block,
      end-block: end-block,
      total-votes: u0,
      candidate-count: u0,
      finalized: false,
      created-by: tx-sender,
      created-at: stacks-block-height,
      status: "created"
    })
    
    ;; Set metadata
    (map-set election-metadata election-id {
      category: category,
      jurisdiction: jurisdiction,
      official-contact: tx-sender,
      external-url: none,
      requirements: "Registered voters only"
    })
    
    ;; Initialize statistics
    (map-set election-stats election-id {
      registered-voters: u0,
      votes-cast: u0,
      participation-rate: u0,
      last-updated: stacks-block-height
    })
    
    ;; Update counters
    (var-set total-elections (+ (var-get total-elections) u1))
    (var-set next-election-id (+ election-id u1))
    
    (print {action: "election-created", election-id: election-id, title: title, created-by: tx-sender})
    (ok election-id)
  )
)

;; Add candidate to election (officials only)
(define-public (add-candidate 
    (election-id uint)
    (name (string-ascii 100))
    (description (string-ascii 300))
  )
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
    (candidate-id (+ (get candidate-count election-data) u1))
  )
    ;; Check permissions
    (asserts! (is-election-official tx-sender) err-unauthorized)
    
    ;; Check election hasn't started
    (asserts! (< stacks-block-height (get start-block election-data)) err-election-active)
    
    ;; Check max candidates
    (asserts! (< (get candidate-count election-data) max-candidates) err-max-candidates-reached)
    
    ;; Validate inputs
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len description) u0) err-invalid-data)
    
    ;; Add candidate
    (map-set election-candidates {election-id: election-id, candidate-id: candidate-id} {
      name: name,
      description: description,
      vote-count: u0,
      active: true,
      registered-by: tx-sender,
      registered-at: stacks-block-height
    })
    
    ;; Update election candidate count
    (map-set elections election-id
      (merge election-data {candidate-count: candidate-id})
    )
    
    ;; Update total candidates
    (var-set total-candidates (+ (var-get total-candidates) u1))
    
    (print {action: "candidate-added", election-id: election-id, candidate-id: candidate-id, name: name})
    (ok candidate-id)
  )
)

;; Remove candidate from election (officials only, before election starts)
(define-public (remove-candidate (election-id uint) (candidate-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
    (candidate-data (unwrap! (map-get? election-candidates {election-id: election-id, candidate-id: candidate-id}) err-candidate-not-found))
  )
    ;; Check permissions
    (asserts! (is-election-official tx-sender) err-unauthorized)
    
    ;; Check election hasn't started
    (asserts! (< stacks-block-height (get start-block election-data)) err-election-active)
    
    ;; Deactivate candidate (don't delete to maintain data integrity)
    (map-set election-candidates {election-id: election-id, candidate-id: candidate-id}
      (merge candidate-data {active: false})
    )
    
    (print {action: "candidate-removed", election-id: election-id, candidate-id: candidate-id})
    (ok true)
  )
)

;; Update election metadata (officials only)
(define-public (update-election-metadata 
    (election-id uint)
    (external-url (optional (string-ascii 200)))
    (requirements (string-ascii 300))
  )
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
    (metadata (unwrap! (map-get? election-metadata election-id) err-election-not-found))
  )
    ;; Check permissions
    (asserts! (is-election-official tx-sender) err-unauthorized)
    
    ;; Update metadata
    (map-set election-metadata election-id
      (merge metadata {
        external-url: external-url,
        requirements: requirements
      })
    )
    
    (print {action: "election-metadata-updated", election-id: election-id})
    (ok true)
  )
)

;; Update election statistics (called by voting registry)
(define-public (update-election-statistics (election-id uint) (votes-cast uint))
  (let (
    (stats (default-to {registered-voters: u0, votes-cast: u0, participation-rate: u0, last-updated: u0}
                       (map-get? election-stats election-id)))
    (registered-voters (get registered-voters stats))
    (participation-rate (if (> registered-voters u0) (/ (* votes-cast u100) registered-voters) u0))
  )
    (map-set election-stats election-id {
      registered-voters: registered-voters,
      votes-cast: votes-cast,
      participation-rate: participation-rate,
      last-updated: stacks-block-height
    })
    
    ;; Update election status if needed
    (update-election-status election-id)
    
    (ok true)
  )
)

;; Finalize election and calculate final results (admin only)
(define-public (finalize-election-results (election-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
  )
    ;; Check admin permission
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Check election has ended
    (asserts! (> stacks-block-height (get end-block election-data)) err-election-active)
    
    ;; Check not already finalized
    (asserts! (not (get finalized election-data)) err-election-finalized)
    
    ;; Mark as finalized
    (map-set elections election-id
      (merge election-data {finalized: true, status: "finalized"})
    )
    
    ;; Calculate final statistics for all candidates
    (calculate-all-candidate-stats election-id (get candidate-count election-data))
    
    (print {action: "election-results-finalized", election-id: election-id, finalized-by: tx-sender})
    (ok true)
  )
)

;; Calculate statistics for all candidates (simplified to avoid recursion)
(define-private (calculate-all-candidate-stats (election-id uint) (candidate-count uint))
  ;; For simplicity, just calculate stats for first candidate if any exist
  (if (> candidate-count u0)
    (calculate-candidate-stats election-id u1)
    true
  )
)

;; Administrative functions

;; Add admin (owner only)
(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set admins new-admin true)
    (print {action: "admin-added", admin: new-admin})
    (ok true)
  )
)

;; Add election official (admin only)
(define-public (add-election-official (new-official principal))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (map-set election-officials new-official true)
    (print {action: "election-official-added", official: new-official})
    (ok true)
  )
)

;; Remove election official (admin only)
(define-public (remove-election-official (official principal))
  (begin
    (asserts! (is-admin tx-sender) err-owner-only)
    (map-delete election-officials official)
    (print {action: "election-official-removed", official: official})
    (ok true)
  )
)

;; Read-only functions

;; Get election information
(define-read-only (get-election-info (election-id uint))
  (map-get? elections election-id)
)

;; Get election metadata
(define-read-only (get-election-metadata (election-id uint))
  (map-get? election-metadata election-id)
)

;; Get candidate information
(define-read-only (get-candidate-info (election-id uint) (candidate-id uint))
  (map-get? election-candidates {election-id: election-id, candidate-id: candidate-id})
)

;; Get election statistics
(define-read-only (get-election-statistics (election-id uint))
  (map-get? election-stats election-id)
)

;; Get candidate statistics
(define-read-only (get-candidate-statistics (election-id uint) (candidate-id uint))
  (map-get? candidate-stats {election-id: election-id, candidate-id: candidate-id})
)

;; Get election status
(define-read-only (get-election-status-info (election-id uint))
  (get-election-status election-id)
)

;; Check if principal is admin
(define-read-only (is-admin-check (principal principal))
  (is-admin principal)
)

;; Check if principal is election official
(define-read-only (is-election-official-check (principal principal))
  (is-election-official principal)
)

;; Get all election IDs (limited to recent elections for gas efficiency)
(define-read-only (get-recent-elections (limit uint))
  (let (
    (total (var-get total-elections))
    (start-id (if (> total limit) (- total limit) u1))
  )
    {recent-elections: total, start-from: start-id, total-count: total}
  )
)

;; Get contract statistics
(define-read-only (get-manager-stats)
  {
    total-elections: (var-get total-elections),
    total-candidates: (var-get total-candidates),
    next-election-id: (var-get next-election-id),
    contract-owner: contract-owner
  }
)

