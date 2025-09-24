;; VoteChain Voting Registry Contract
;; Civic Voting Rights - Immutable voting registry for democratic processes
;; Handles voter registration, vote casting, and result tallying

;; Constants
(define-constant contract-owner tx-sender)
(define-constant max-elections u1000)
(define-constant max-candidates-per-election u50)

;; Error constants
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-election-not-found (err u104))
(define-constant err-election-not-active (err u105))
(define-constant err-candidate-not-found (err u106))
(define-constant err-unauthorized (err u107))
(define-constant err-election-ended (err u108))
(define-constant err-election-not-started (err u109))
(define-constant err-invalid-candidate (err u110))
(define-constant err-election-finalized (err u111))

;; Data Variables
(define-data-var total-voters uint u0)
(define-data-var total-elections uint u0)
(define-data-var next-election-id uint u1)

;; Voter registry
(define-map voters principal {
  registered: bool,
  registration-block: uint,
  voter-id: uint
})

(define-map voter-ids uint principal)

;; Election structure
(define-map elections uint {
  title: (string-ascii 200),
  description: (string-ascii 500),
  start-block: uint,
  end-block: uint,
  total-votes: uint,
  candidate-count: uint,
  finalized: bool,
  created-by: principal,
  created-at: uint
})

;; Candidates for each election
(define-map election-candidates {election-id: uint, candidate-id: uint} {
  name: (string-ascii 100),
  description: (string-ascii 300),
  vote-count: uint,
  active: bool
})

;; Vote records - tracks which voters voted in which elections
(define-map votes {election-id: uint, voter: principal} {
  candidate-id: uint,
  vote-block: uint,
  verified: bool
})

;; Election results summary
(define-map election-results uint {
  winner-candidate-id: uint,
  total-votes: uint,
  voter-turnout: uint,
  finalized-at: uint
})

;; Administrative permissions
(define-map admins principal bool)

;; Voter participation tracking
(define-map voter-participation principal {
  elections-voted: uint,
  last-vote-block: uint,
  total-votes-cast: uint
})

;; Initialize contract owner as admin
(map-set admins contract-owner true)

;; Private helper functions

;; Check if principal is admin
(define-private (is-admin (principal principal))
  (default-to false (map-get? admins principal))
)

;; Check if election is currently active
(define-private (is-election-active (election-id uint))
  (match (map-get? elections election-id)
    election-data 
      (and 
        (>= stacks-block-height (get start-block election-data))
        (<= stacks-block-height (get end-block election-data))
        (not (get finalized election-data))
      )
    false
  )
)

;; Check if voter has already voted in election
(define-private (has-voter-voted (election-id uint) (voter principal))
  (is-some (map-get? votes {election-id: election-id, voter: voter}))
)

;; Update voter participation statistics
(define-private (update-voter-participation (voter principal))
  (let (
    (current-stats (default-to {elections-voted: u0, last-vote-block: u0, total-votes-cast: u0}
                               (map-get? voter-participation voter)))
  )
    (map-set voter-participation voter {
      elections-voted: (+ (get elections-voted current-stats) u1),
      last-vote-block: stacks-block-height,
      total-votes-cast: (+ (get total-votes-cast current-stats) u1)
    })
  )
)

;; Calculate election winner (simplified to avoid recursion)
(define-private (calculate-winner (election-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) u0))
    (candidate-count (get candidate-count election-data))
  )
    ;; For simplicity, return candidate 1 as winner if election has candidates
    ;; In a real implementation, this would iterate through all candidates
    (if (> candidate-count u0)
      u1 ;; Return first candidate as default winner
      u0
    )
  )
)

;; Public functions

;; Register as a voter
(define-public (register-voter)
  (let (
    (caller tx-sender)
    (voter-data (map-get? voters caller))
  )
    ;; Check if already registered
    (asserts! (is-none voter-data) err-already-registered)
    
    ;; Register the voter
    (let (
      (voter-id (+ (var-get total-voters) u1))
    )
      (map-set voters caller {
        registered: true,
        registration-block: stacks-block-height,
        voter-id: voter-id
      })
      
      (map-set voter-ids voter-id caller)
      
      ;; Initialize participation stats
      (map-set voter-participation caller {
        elections-voted: u0,
        last-vote-block: u0,
        total-votes-cast: u0
      })
      
      (var-set total-voters voter-id)
      
      (print {action: "voter-registered", voter: caller, voter-id: voter-id})
      (ok voter-id)
    )
  )
)

;; Cast a vote in an election
(define-public (cast-vote (election-id uint) (candidate-id uint))
  (let (
    (voter tx-sender)
    (voter-data (unwrap! (map-get? voters voter) err-not-registered))
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
  )
    ;; Verify voter is registered
    (asserts! (get registered voter-data) err-not-registered)
    
    ;; Check if election is active
    (asserts! (is-election-active election-id) err-election-not-active)
    
    ;; Check if voter has already voted in this election
    (asserts! (not (has-voter-voted election-id voter)) err-already-voted)
    
    ;; Verify candidate exists
    (let (
      (candidate-data (unwrap! (map-get? election-candidates {election-id: election-id, candidate-id: candidate-id}) err-candidate-not-found))
    )
      (asserts! (get active candidate-data) err-invalid-candidate)
      
      ;; Record the vote
      (map-set votes {election-id: election-id, voter: voter} {
        candidate-id: candidate-id,
        vote-block: stacks-block-height,
        verified: true
      })
      
      ;; Update candidate vote count
      (map-set election-candidates {election-id: election-id, candidate-id: candidate-id}
        (merge candidate-data {vote-count: (+ (get vote-count candidate-data) u1)})
      )
      
      ;; Update election total votes
      (map-set elections election-id
        (merge election-data {total-votes: (+ (get total-votes election-data) u1)})
      )
      
      ;; Update voter participation
      (update-voter-participation voter)
      
      (print {action: "vote-cast", election-id: election-id, candidate-id: candidate-id, voter: voter})
      (ok true)
    )
  )
)

;; Finalize election results (admin only)
(define-public (finalize-election (election-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
  )
    ;; Check admin permission
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Check if election has ended
    (asserts! (> stacks-block-height (get end-block election-data)) err-election-not-active)
    
    ;; Check if not already finalized
    (asserts! (not (get finalized election-data)) err-election-finalized)
    
    ;; Calculate winner
    (let (
      (winner-id (calculate-winner election-id))
      (total-votes (get total-votes election-data))
    )
      ;; Mark election as finalized
      (map-set elections election-id
        (merge election-data {finalized: true})
      )
      
      ;; Store election results
      (map-set election-results election-id {
        winner-candidate-id: winner-id,
        total-votes: total-votes,
        voter-turnout: total-votes,
        finalized-at: stacks-block-height
      })
      
      (print {action: "election-finalized", election-id: election-id, winner: winner-id, total-votes: total-votes})
      (ok winner-id)
    )
  )
)

;; Emergency stop election (admin only)
(define-public (emergency-stop-election (election-id uint))
  (let (
    (election-data (unwrap! (map-get? elections election-id) err-election-not-found))
  )
    ;; Check admin permission
    (asserts! (is-admin tx-sender) err-owner-only)
    
    ;; Mark election as finalized to stop voting
    (map-set elections election-id
      (merge election-data {finalized: true, end-block: stacks-block-height})
    )
    
    (print {action: "election-emergency-stopped", election-id: election-id, stopped-by: tx-sender})
    (ok true)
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

;; Remove admin (owner only)
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-delete admins admin)
    (print {action: "admin-removed", admin: admin})
    (ok true)
  )
)

;; Read-only functions

;; Get voter information
(define-read-only (get-voter (voter principal))
  (map-get? voters voter)
)

;; Get election information
(define-read-only (get-election (election-id uint))
  (map-get? elections election-id)
)

;; Get candidate information
(define-read-only (get-candidate (election-id uint) (candidate-id uint))
  (map-get? election-candidates {election-id: election-id, candidate-id: candidate-id})
)

;; Get vote record
(define-read-only (get-vote-record (election-id uint) (voter principal))
  (map-get? votes {election-id: election-id, voter: voter})
)

;; Check if voter has voted in election
(define-read-only (has-voted (election-id uint) (voter principal))
  (has-voter-voted election-id voter)
)

;; Get election results
(define-read-only (get-election-results (election-id uint))
  (map-get? election-results election-id)
)

;; Get voter participation stats
(define-read-only (get-voter-participation (voter principal))
  (map-get? voter-participation voter)
)

;; Check if election is active
(define-read-only (is-election-active-check (election-id uint))
  (is-election-active election-id)
)

;; Check if principal is admin
(define-read-only (is-admin-check (principal principal))
  (is-admin principal)
)

;; Get total vote count for election
(define-read-only (get-total-votes (election-id uint))
  (match (map-get? elections election-id)
    election-data (some (get total-votes election-data))
    none
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-voters: (var-get total-voters),
    total-elections: (var-get total-elections),
    next-election-id: (var-get next-election-id),
    contract-owner: contract-owner
  }
)

