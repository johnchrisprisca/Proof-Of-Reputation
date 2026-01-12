;; Reputation-Based Identity Protocol Smart Contract
;;
;; A decentralized identity verification system using stake-based reputation mechanics.
;; Users lock collateral tokens to participate, receive endorsements from verified peers,
;; and build reputation scores that decay over time. The protocol prevents sybil attacks
;; through economic incentives and social validation requirements without centralized authorities.

;; Protocol administrator and governance parameters
(define-data-var contract-administrator principal tx-sender)
(define-data-var minimum-stake-requirement uint u1000000)
(define-data-var endorsements-needed-for-verification uint u3)
(define-data-var endorsement-cooldown-blocks uint u144)
(define-data-var reputation-decay-per-day uint u10)
(define-data-var verification-expiry-blocks uint u4320)

;; Error constants for operation failures
(define-constant ERR-UNAUTHORIZED-ACCESS u1)
(define-constant ERR-DUPLICATE-ENDORSEMENT u2)
(define-constant ERR-INSUFFICIENT-STAKE u3)
(define-constant ERR-TIMELOCK-ACTIVE u4)
(define-constant ERR-SELF-ENDORSEMENT-FORBIDDEN u5)
(define-constant ERR-ACCOUNT-SUSPENDED u6)
(define-constant ERR-REPUTATION-TOO-LOW u7)
(define-constant ERR-VERIFICATION-FAILED u8)
(define-constant ERR-INVALID-PARAMETER u9)
(define-constant ERR-ARITHMETIC-OVERFLOW u10)
(define-constant ERR-INVALID-PRINCIPAL u11)
(define-constant ERR-INVALID-TEXT-INPUT u12)

;; Calculation constants for reputation mechanics
(define-constant MAXIMUM-REPUTATION-SCORE u1000)
(define-constant MINIMUM-REPORTER-REPUTATION u500)
(define-constant REPUTATION-PRECISION-DIVISOR u100)
(define-constant STAKE-REPUTATION-MULTIPLIER u30)
(define-constant ENDORSEMENT-REPUTATION-MULTIPLIER u20)
(define-constant BLOCKS-PER-DAY u144)
(define-constant REPUTATION-PER-ENDORSEMENT u10)

;; Tracks token collateral locked by each participant
(define-map participant-stakes
  { participant: principal }
  {
    locked-amount: uint,
    unlock-height: uint
  })

;; Records endorsement history for reputation building
(define-map endorsement-records
  { participant: principal }
  {
    total-endorsements: uint,
    last-endorsement-height: uint
  })

;; Stores calculated reputation with timestamp for decay
(define-map reputation-registry
  { participant: principal }
  {
    current-score: uint,
    last-updated-height: uint
  })

;; Maps individual endorsement relationships between users
(define-map endorsement-ledger
  { endorser: principal, endorsed: principal }
  {
    endorsement-height: uint,
    endorser-weight: uint
  })

;; Manages account suspensions and violation records
(define-map suspension-records
  { suspended-account: principal }
  {
    is-active: bool,
    reason: (string-utf8 100)
  })

;; Gets the current blockchain height
(define-private (get-block-height)
  block-height)

;; Returns the smaller of two values
(define-private (min-value (first uint) (second uint))
  (if (<= first second) first second))

;; Safely adds two integers with overflow protection
(define-private (safe-add (first uint) (second uint))
  (let ((result (+ first second)))
    (if (>= result first)
        (ok result)
        (err ERR-ARITHMETIC-OVERFLOW))))

;; Checks whether an account is currently suspended
(define-private (is-account-suspended (account principal))
  (is-some (map-get? suspension-records { suspended-account: account })))

;; Calculates reputation with time-based decay from stake and endorsements
(define-read-only (calculate-reputation (account principal))
  (let
    (
      (stake-info (default-to { locked-amount: u0, unlock-height: u0 }
                              (map-get? participant-stakes { participant: account })))
      (endorsement-info (default-to { total-endorsements: u0, last-endorsement-height: u0 }
                                   (map-get? endorsement-records { participant: account })))
      (reputation-info (default-to { current-score: u0, last-updated-height: u0 }
                                  (map-get? reputation-registry { participant: account })))
      (now (get-block-height))
      (stake-factor (/ (get locked-amount stake-info) (var-get minimum-stake-requirement)))
      (endorsement-contribution (* (get total-endorsements endorsement-info) REPUTATION-PER-ENDORSEMENT))
      (blocks-elapsed (if (> now (get last-updated-height reputation-info))
                             (- now (get last-updated-height reputation-info))
                             u0))
      (decay-percentage (min-value u100
                                      (* (var-get reputation-decay-per-day)
                                         (/ blocks-elapsed BLOCKS-PER-DAY))))
      (remaining-percentage (- u100 decay-percentage))
      (base-reputation (+ (* stake-factor STAKE-REPUTATION-MULTIPLIER)
                         (* endorsement-contribution ENDORSEMENT-REPUTATION-MULTIPLIER)))
      (decayed-reputation (/ (* base-reputation remaining-percentage) REPUTATION-PRECISION-DIVISOR))
    )
    (min-value MAXIMUM-REPUTATION-SCORE decayed-reputation)))

;; Saves the recalculated reputation score to storage
(define-private (update-reputation-score (account principal))
  (let
    (
      (new-score (calculate-reputation account))
      (now (get-block-height))
    )
    (map-set reputation-registry
      { participant: account }
      { current-score: new-score, last-updated-height: now })
    new-score))

;; Locks tokens as collateral with a time-based unlock schedule
(define-public (deposit-stake (amount uint) (lock-duration uint))
  (begin
    (asserts! (> amount u0) (err ERR-INVALID-PARAMETER))
    (asserts! (> lock-duration u0) (err ERR-INVALID-PARAMETER))
    
    (let
      (
        (depositor tx-sender)
        (existing-stake (default-to { locked-amount: u0, unlock-height: u0 }
                                  (map-get? participant-stakes { participant: depositor })))
        (now (get-block-height))
        (new-unlock-height (+ now lock-duration))
        (final-unlock-height (if (> (get unlock-height existing-stake) new-unlock-height)
                                (get unlock-height existing-stake)
                                new-unlock-height))
      )
      (begin
        (asserts! (not (is-account-suspended depositor)) (err ERR-ACCOUNT-SUSPENDED))
        
        (try! (stx-transfer? amount depositor (as-contract tx-sender)))
        
        (match (safe-add (get locked-amount existing-stake) amount)
          new-total (begin
            (map-set participant-stakes
              { participant: depositor }
              {
                locked-amount: new-total,
                unlock-height: final-unlock-height
              })
            
            (update-reputation-score depositor)
            (ok true))
          overflow-error (err overflow-error))))))

;; Withdraws unlocked collateral after the lock period expires
(define-public (withdraw-stake (amount uint))
  (begin
    (asserts! (> amount u0) (err ERR-INVALID-PARAMETER))
    
    (let
      (
        (withdrawer tx-sender)
        (stake-info (default-to { locked-amount: u0, unlock-height: u0 }
                                 (map-get? participant-stakes { participant: withdrawer })))
        (now (get-block-height))
        (new-balance (- (get locked-amount stake-info) amount))
      )
      (begin
        (asserts! (not (is-account-suspended withdrawer)) (err ERR-ACCOUNT-SUSPENDED))
        (asserts! (>= now (get unlock-height stake-info)) (err ERR-TIMELOCK-ACTIVE))
        (asserts! (<= amount (get locked-amount stake-info)) (err ERR-INSUFFICIENT-STAKE))
        (asserts! (or (is-eq new-balance u0)
                     (>= new-balance (var-get minimum-stake-requirement)))
                 (err ERR-INSUFFICIENT-STAKE))
        
        (try! (as-contract (stx-transfer? amount (as-contract tx-sender) withdrawer)))
        
        (map-set participant-stakes
          { participant: withdrawer }
          {
            locked-amount: new-balance,
            unlock-height: (if (is-eq new-balance u0) u0 (get unlock-height stake-info))
          })
        
        (update-reputation-score withdrawer)
        (ok true)))))

;; Provides a reputation-weighted endorsement to another participant
(define-public (endorse-participant (target principal))
  (begin
    (asserts! (not (is-eq target (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (not (is-account-suspended target)) (err ERR-ACCOUNT-SUSPENDED))
    
    (let
      (
        (endorser tx-sender)
        (endorser-stake (default-to { locked-amount: u0, unlock-height: u0 }
                                   (map-get? participant-stakes { participant: endorser })))
        (endorser-reputation (calculate-reputation endorser))
        (now (get-block-height))
        (target-endorsements (default-to { total-endorsements: u0, last-endorsement-height: u0 }
                                        (map-get? endorsement-records { participant: target })))
        (prior-endorsement (default-to { endorsement-height: u0, endorser-weight: u0 }
                                        (map-get? endorsement-ledger
                                                 { endorser: endorser, endorsed: target })))
      )
      (begin
        (asserts! (not (is-eq endorser target)) (err ERR-SELF-ENDORSEMENT-FORBIDDEN))
        (asserts! (>= (get locked-amount endorser-stake) (var-get minimum-stake-requirement)) (err ERR-INSUFFICIENT-STAKE))
        (asserts! (not (is-account-suspended endorser)) (err ERR-ACCOUNT-SUSPENDED))
        (asserts! (or (is-eq (get endorsement-height prior-endorsement) u0)
                     (>= now (+ (get endorsement-height prior-endorsement)
                                         (var-get endorsement-cooldown-blocks))))
                 (err ERR-TIMELOCK-ACTIVE))
        
        (let
          ((endorsement-value (/ endorser-reputation REPUTATION-PRECISION-DIVISOR)))
          
          (map-set endorsement-ledger
            { endorser: endorser, endorsed: target }
            { endorsement-height: now, endorser-weight: endorsement-value })
          
          (match (safe-add (get total-endorsements target-endorsements) u1)
            new-count (begin
              (map-set endorsement-records
                { participant: target }
                { total-endorsements: new-count, last-endorsement-height: now })
              
              (update-reputation-score target)
              (ok true))
            overflow-error (err overflow-error)))))))

;; Determines if an account meets all verification requirements
(define-read-only (is-verified (account principal))
  (let
    (
      (endorsement-info (default-to { total-endorsements: u0, last-endorsement-height: u0 }
                                   (map-get? endorsement-records { participant: account })))
      (stake-info (default-to { locked-amount: u0, unlock-height: u0 }
                              (map-get? participant-stakes { participant: account })))
      (now (get-block-height))
      (expiry-threshold (if (>= now (var-get verification-expiry-blocks))
                            (- now (var-get verification-expiry-blocks))
                            u0))
      (sufficient-endorsements (>= (get total-endorsements endorsement-info) (var-get endorsements-needed-for-verification)))
      (sufficient-stake (>= (get locked-amount stake-info) (var-get minimum-stake-requirement)))
      (recent-activity (>= (get last-endorsement-height endorsement-info) expiry-threshold))
      (not-suspended (not (is-account-suspended account)))
    )
    (and sufficient-endorsements sufficient-stake recent-activity not-suspended)))

;; Returns the current reputation score for any account
(define-read-only (get-reputation (account principal))
  (calculate-reputation account))

;; Returns stake information for a participant
(define-read-only (get-stake (account principal))
  (default-to { locked-amount: u0, unlock-height: u0 }
              (map-get? participant-stakes { participant: account })))

;; Returns the current endorsement threshold requirement
(define-read-only (get-endorsement-threshold)
  (var-get endorsements-needed-for-verification))

;; Checks suspension status of an account
(define-read-only (is-suspended (account principal))
  (if (is-account-suspended account)
      (get is-active (unwrap-panic (map-get? suspension-records { suspended-account: account })))
      false))

;; Returns endorsement statistics for an account
(define-read-only (get-endorsements (account principal))
  (default-to { total-endorsements: u0, last-endorsement-height: u0 }
              (map-get? endorsement-records { participant: account })))

;; Triggers a reputation recalculation for any participant
(define-public (refresh-reputation (target principal))
  (begin
    (asserts! (not (is-eq target (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (not (is-account-suspended target)) (err ERR-ACCOUNT-SUSPENDED))
    
    (ok (update-reputation-score target))))

;; Updates the minimum number of endorsements required for verification
(define-public (set-endorsement-threshold (new-value uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (> new-value u0) (err ERR-INVALID-PARAMETER))
    (var-set endorsements-needed-for-verification new-value)
    (ok true)))

;; Adjusts the minimum stake amount required for participation
(define-public (set-minimum-stake (new-value uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (> new-value u0) (err ERR-INVALID-PARAMETER))
    (var-set minimum-stake-requirement new-value)
    (ok true)))

;; Changes the daily reputation decay rate
(define-public (set-decay-rate (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (<= new-percentage u100) (err ERR-INVALID-PARAMETER))
    (var-set reputation-decay-per-day new-percentage)
    (ok true)))

;; Suspends an account with a documented reason
(define-public (suspend-account (target principal) (reason (string-utf8 100)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (not (is-eq target (var-get contract-administrator))) (err ERR-INVALID-PARAMETER))
    (asserts! (not (is-eq target (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (> (len reason) u0) (err ERR-INVALID-TEXT-INPUT))
    
    (map-set suspension-records
      { suspended-account: target }
      { is-active: true, reason: reason })
    (ok true)))

;; Removes suspension from an account
(define-public (unsuspend-account (target principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (not (is-eq target (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (is-account-suspended target) (err ERR-INVALID-PARAMETER))
    
    (map-delete suspension-records { suspended-account: target })
    (ok true)))

;; Transfers admin privileges to a new address
(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (not (is-eq new-admin tx-sender)) (err ERR-INVALID-PARAMETER))
    (asserts! (not (is-eq new-admin (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    
    (var-set contract-administrator new-admin)
    (ok true)))

;; Allows high-reputation users to report violations
(define-public (report-violation (suspected-account principal) (evidence (string-utf8 500)))
  (begin
    (asserts! (not (is-eq suspected-account (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (> (len evidence) u0) (err ERR-INVALID-TEXT-INPUT))
    (asserts! (not (is-account-suspended suspected-account)) (err ERR-ACCOUNT-SUSPENDED))
    
    (let
      (
        (reporter tx-sender)
        (reporter-stake (default-to { locked-amount: u0, unlock-height: u0 }
                                   (map-get? participant-stakes { participant: reporter })))
        (reporter-reputation (calculate-reputation reporter))
      )
      (begin
        (asserts! (not (is-account-suspended reporter)) (err ERR-ACCOUNT-SUSPENDED))
        (asserts! (>= (get locked-amount reporter-stake) (var-get minimum-stake-requirement)) (err ERR-INSUFFICIENT-STAKE))
        (asserts! (>= reporter-reputation MINIMUM-REPORTER-REPUTATION) (err ERR-REPUTATION-TOO-LOW))
        
        (print {
          event: "violation-reported",
          reporter: reporter,
          suspect: suspected-account,
          evidence: evidence,
          block: (get-block-height)
        })
        (ok true)))))

;; Transfers stake between verified participants
(define-public (transfer-stake (recipient principal) (amount uint))
  (begin
    (asserts! (> amount u0) (err ERR-INVALID-PARAMETER))
    (asserts! (not (is-eq recipient (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    (asserts! (not (is-account-suspended recipient)) (err ERR-ACCOUNT-SUSPENDED))
    
    (let
      (
        (sender tx-sender)
        (sender-stake (default-to { locked-amount: u0, unlock-height: u0 }
                                 (map-get? participant-stakes { participant: sender })))
        (recipient-stake (default-to { locked-amount: u0, unlock-height: u0 }
                                    (map-get? participant-stakes { participant: recipient })))
        (sender-new-balance (- (get locked-amount sender-stake) amount))
      )
      (begin
        (asserts! (not (is-account-suspended sender)) (err ERR-ACCOUNT-SUSPENDED))
        (asserts! (<= amount (get locked-amount sender-stake)) (err ERR-INSUFFICIENT-STAKE))
        (asserts! (or (is-eq sender-new-balance u0)
                     (>= sender-new-balance (var-get minimum-stake-requirement)))
                 (err ERR-INSUFFICIENT-STAKE))
        
        (map-set participant-stakes
          { participant: sender }
          {
            locked-amount: sender-new-balance,
            unlock-height: (if (is-eq sender-new-balance u0) u0 (get unlock-height sender-stake))
          })
        
        (match (safe-add (get locked-amount recipient-stake) amount)
          recipient-new-balance (begin
            (map-set participant-stakes
              { participant: recipient }
              {
                locked-amount: recipient-new-balance,
                unlock-height: (if (> (get unlock-height recipient-stake) (get unlock-height sender-stake))
                                        (get unlock-height recipient-stake)
                                        (get unlock-height sender-stake))
              })
            
            (update-reputation-score sender)
            (update-reputation-score recipient)
            (ok true))
          overflow-error (err overflow-error))))))

;; Initializes the protocol with a designated administrator
(define-public (initialize-protocol (admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-administrator)) (err ERR-UNAUTHORIZED-ACCESS))
    (asserts! (not (is-eq admin tx-sender)) (err ERR-INVALID-PARAMETER))
    (asserts! (not (is-eq admin (as-contract tx-sender))) (err ERR-INVALID-PRINCIPAL))
    
    (var-set contract-administrator admin)
    (ok true)))