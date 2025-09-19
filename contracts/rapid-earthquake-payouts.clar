;; rapid-earthquake-payouts.clar
;; Instant claim processing for qualifying seismic events

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_PAYOUT_AMOUNT u1000000)
(define-constant MAX_PAYOUT_AMOUNT u1000000000)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_POLICY_NOT_FOUND (err u301))
(define-constant ERR_INSUFFICIENT_FUNDS (err u302))
(define-constant ERR_INVALID_PAYOUT_AMOUNT (err u303))

;; Data structures
(define-map insurance-policies
  { policy-id: (string-ascii 64) }
  {
    policyholder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    active: bool,
    magnitude-threshold: uint
  }
)

(define-map payout-claims
  { claim-id: (string-ascii 64) }
  {
    policy-id: (string-ascii 64),
    claim-amount: uint,
    payout-status: (string-ascii 16),
    processed-by: principal
  }
)

(define-data-var total-reserve-fund uint u0)
(define-data-var emergency-pause bool false)

;; Policy management
(define-public (create-insurance-policy
  (policy-id (string-ascii 64))
  (coverage-amount uint)
  (premium-amount uint)
  (magnitude-threshold uint)
)
  (begin
    (asserts! 
      (and (>= coverage-amount MIN_PAYOUT_AMOUNT) (<= coverage-amount MAX_PAYOUT_AMOUNT))
      ERR_INVALID_PAYOUT_AMOUNT
    )
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policyholder: tx-sender,
        coverage-amount: coverage-amount,
        premium-paid: premium-amount,
        active: true,
        magnitude-threshold: magnitude-threshold
      }
    )
    (var-set total-reserve-fund (+ (var-get total-reserve-fund) premium-amount))
    (ok policy-id)
  )
)

;; Process earthquake claim
(define-public (process-earthquake-claim
  (claim-id (string-ascii 64))
  (policy-id (string-ascii 64))
  (event-magnitude uint)
  (damage-score uint)
)
  (let (
    (policy-data (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (base-coverage (get coverage-amount policy-data))
    (payout-percentage (if (> damage-score u100) u100 damage-score))
    (calculated-payout (/ (* base-coverage payout-percentage) u100))
    (final-payout (if (> calculated-payout MIN_PAYOUT_AMOUNT) calculated-payout MIN_PAYOUT_AMOUNT))
  )
    (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
    (asserts! (get active policy-data) ERR_POLICY_NOT_FOUND)
    (asserts! (>= event-magnitude (get magnitude-threshold policy-data)) ERR_UNAUTHORIZED)
    (asserts! (>= (var-get total-reserve-fund) final-payout) ERR_INSUFFICIENT_FUNDS)
    
    (map-set payout-claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claim-amount: final-payout,
        payout-status: "approved",
        processed-by: tx-sender
      }
    )
    
    (var-set total-reserve-fund (- (var-get total-reserve-fund) final-payout))
    (ok final-payout)
  )
)

;; Query functions
(define-read-only (get-policy-details (policy-id (string-ascii 64)))
  (map-get? insurance-policies { policy-id: policy-id })
)

(define-read-only (get-claim-details (claim-id (string-ascii 64)))
  (map-get? payout-claims { claim-id: claim-id })
)

(define-read-only (calculate-premium 
  (coverage-amount uint)
  (magnitude-threshold uint)
)
  (let (
    (base-rate u1000)
    (magnitude-factor (/ u6000 magnitude-threshold))
  )
    (/ (* coverage-amount (+ base-rate magnitude-factor)) u1000000)
  )
)

;; Administrative functions
(define-public (add-to-reserve-fund (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set total-reserve-fund (+ (var-get total-reserve-fund) amount))
    (ok (var-get total-reserve-fund))
  )
)

(define-public (emergency-pause-payouts)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set emergency-pause true)
    (ok true)
  )
)

(define-read-only (get-contract-stats)
  {
    total-reserve: (var-get total-reserve-fund),
    emergency-paused: (var-get emergency-pause)
  }
)