;; satellite-damage-assessment.clar
;; Post-earthquake damage analysis using satellite imagery

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MAX_DAMAGE_SCORE u100)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_DAMAGE_SCORE (err u201))
(define-constant ERR_ANALYSIS_NOT_FOUND (err u202))

;; Data structures
(define-map damage-assessments
  { assessment-id: (string-ascii 64) }
  {
    damage-score: uint,
    satellite-provider: (string-ascii 32),
    analysis-timestamp: uint,
    validated: bool
  }
)

(define-map satellite-providers
  { provider-id: (string-ascii 32) }
  {
    authorized: bool,
    reliability-score: uint
  }
)

;; Provider management
(define-public (register-satellite-provider (provider-id (string-ascii 32)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set satellite-providers
      { provider-id: provider-id }
      { authorized: true, reliability-score: u100 }
    ))
  )
)

;; Submit damage assessment
(define-public (submit-damage-assessment
  (assessment-id (string-ascii 64))
  (damage-score uint)
  (satellite-provider (string-ascii 32))
)
  (begin
    (asserts! (<= damage-score MAX_DAMAGE_SCORE) ERR_INVALID_DAMAGE_SCORE)
    (ok (map-set damage-assessments
      { assessment-id: assessment-id }
      {
        damage-score: damage-score,
        satellite-provider: satellite-provider,
        analysis-timestamp: burn-block-height,
        validated: false
      }
    ))
  )
)

;; Validate assessment
(define-public (validate-damage-assessment (assessment-id (string-ascii 64)))
  (let (
    (assessment-data (unwrap! (map-get? damage-assessments { assessment-id: assessment-id }) ERR_ANALYSIS_NOT_FOUND))
  )
    (ok (map-set damage-assessments
      { assessment-id: assessment-id }
      (merge assessment-data { validated: true })
    ))
  )
)

;; Query functions
(define-read-only (get-damage-assessment (assessment-id (string-ascii 64)))
  (map-get? damage-assessments { assessment-id: assessment-id })
)

(define-read-only (is-assessment-validated (assessment-id (string-ascii 64)))
  (match (map-get? damage-assessments { assessment-id: assessment-id })
    assessment-data (get validated assessment-data)
    false
  )
)

(define-read-only (get-provider-info (provider-id (string-ascii 32)))
  (map-get? satellite-providers { provider-id: provider-id })
)

(define-read-only (calculate-damage-severity (damage-score uint))
  (if (<= damage-score u25)
    "minor"
    (if (<= damage-score u50)
      "moderate"
      (if (<= damage-score u75)
        "severe"
        "catastrophic"
      )
    )
  )
)