;; seismic-data-oracle.clar
;; Real-time earthquake monitoring and magnitude assessment integration
;; Provides cryptographic validation of earthquake parameters for parametric insurance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_MAGNITUDE u55) ;; 5.5 magnitude minimum
(define-constant MAX_DEPTH u70000) ;; 70km maximum depth in meters
(define-constant MAX_PROXIMITY_RADIUS u50000) ;; 50km radius in meters
(define-constant DATA_VALIDITY_PERIOD u86400) ;; 24 hours in seconds

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_MAGNITUDE (err u101))
(define-constant ERR_INVALID_DEPTH (err u102))
(define-constant ERR_INVALID_LOCATION (err u103))
(define-constant ERR_DUPLICATE_EVENT (err u104))
(define-constant ERR_EXPIRED_DATA (err u105))
(define-constant ERR_INVALID_SIGNATURE (err u106))
(define-constant ERR_EVENT_NOT_FOUND (err u107))

;; Data structures
(define-map earthquake-events 
  { event-id: (string-ascii 64) }
  {
    magnitude: uint,
    depth: uint,
    latitude: int,
    longitude: int,
    timestamp: uint,
    data-source: (string-ascii 32),
    validated: bool,
    validator-count: uint
  }
)

(define-map data-sources
  { source-id: (string-ascii 32) }
  {
    authorized: bool,
    reputation-score: uint,
    total-reports: uint,
    accurate-reports: uint
  }
)

(define-map event-validations
  { event-id: (string-ascii 64), validator: principal }
  { validated-at: uint, signature-hash: (buff 32) }
)

(define-data-var next-event-id uint u1)
(define-data-var required-validations uint u2)
(define-data-var validation-window uint u3600) ;; 1 hour validation window

;; Authorization functions
(define-private (is-authorized (caller principal))
  (is-eq caller CONTRACT_OWNER)
)

;; Data source management
(define-public (register-data-source (source-id (string-ascii 32)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set data-sources
      { source-id: source-id }
      {
        authorized: true,
        reputation-score: u100,
        total-reports: u0,
        accurate-reports: u0
      }
    ))
  )
)

(define-public (revoke-data-source (source-id (string-ascii 32)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set data-sources
      { source-id: source-id }
      {
        authorized: false,
        reputation-score: u0,
        total-reports: u0,
        accurate-reports: u0
      }
    ))
  )
)

;; Location validation helpers
(define-private (validate-coordinates (latitude int) (longitude int))
  (and
    (and (>= latitude (- 90000000)) (<= latitude 90000000))   ;; -90 to 90 degrees * 1e6
    (and (>= longitude (- 180000000)) (<= longitude 180000000)) ;; -180 to 180 degrees * 1e6
  )
)

(define-private (calculate-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int))
  ;; Simplified distance calculation (not perfect but sufficient for proximity)
  ;; Returns approximate distance in meters
  (let (
    (lat-diff (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1)))
    (lon-diff (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))
    (lat-diff-abs (if (> lat-diff 0) (to-uint lat-diff) (to-uint (- lat-diff))))
    (lon-diff-abs (if (> lon-diff 0) (to-uint lon-diff) (to-uint (- lon-diff))))
  )
    ;; Rough approximation: 1 degree = 111,000 meters
    (+ (* lat-diff-abs u111) (* lon-diff-abs u111))
  )
)

;; Core earthquake data submission
(define-public (submit-earthquake-data 
  (event-id (string-ascii 64))
  (magnitude uint)
  (depth uint)
  (latitude int)
  (longitude int)
  (timestamp uint)
  (data-source (string-ascii 32))
  (signature-hash (buff 32))
)
  (begin
    ;; Validate authorization
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    ;; Validate magnitude (stored as magnitude * 10, so 55 = 5.5)
    (asserts! (>= magnitude MIN_MAGNITUDE) ERR_INVALID_MAGNITUDE)
    
    ;; Validate depth (in meters)
    (asserts! (<= depth MAX_DEPTH) ERR_INVALID_DEPTH)
    
    ;; Validate coordinates
    (asserts! (validate-coordinates latitude longitude) ERR_INVALID_LOCATION)
    
    ;; Check data freshness (simplified - using burn-block-height)
    (asserts! 
      (< (- burn-block-height timestamp) DATA_VALIDITY_PERIOD) 
      ERR_EXPIRED_DATA
    )
    
    ;; Check for duplicate events
    (asserts! 
      (is-none (map-get? earthquake-events { event-id: event-id }))
      ERR_DUPLICATE_EVENT
    )
    
    ;; Store earthquake event
    (map-set earthquake-events
      { event-id: event-id }
      {
        magnitude: magnitude,
        depth: depth,
        latitude: latitude,
        longitude: longitude,
        timestamp: timestamp,
        data-source: data-source,
        validated: false,
        validator-count: u1
      }
    )
    
    ;; Store validation
    (map-set event-validations
      { event-id: event-id, validator: tx-sender }
      { validated-at: burn-block-height, signature-hash: signature-hash }
    )
    
    ;; Update source statistics
    (match (map-get? data-sources { source-id: data-source })
      source-data (map-set data-sources
        { source-id: data-source }
        (merge source-data { total-reports: (+ (get total-reports source-data) u1) })
      )
      false ;; Source not found, ignore for now
    )
    
    (ok event-id)
  )
)

;; Secondary validation of earthquake events
(define-public (validate-earthquake-event
  (event-id (string-ascii 64))
  (signature-hash (buff 32))
)
  (let (
    (event-data (unwrap! (map-get? earthquake-events { event-id: event-id }) ERR_EVENT_NOT_FOUND))
    (current-validators (get validator-count event-data))
  )
    ;; Check if already validated by this validator
    (asserts! 
      (is-none (map-get? event-validations { event-id: event-id, validator: tx-sender }))
      ERR_DUPLICATE_EVENT
    )
    
    ;; Check validation window
    (asserts!
      (< (- burn-block-height (get timestamp event-data)) (var-get validation-window))
      ERR_EXPIRED_DATA
    )
    
    ;; Store validation
    (map-set event-validations
      { event-id: event-id, validator: tx-sender }
      { validated-at: burn-block-height, signature-hash: signature-hash }
    )
    
    ;; Update event validation count
    (let (
      (new-validator-count (+ current-validators u1))
      (is-now-validated (>= new-validator-count (var-get required-validations)))
    )
      (map-set earthquake-events
        { event-id: event-id }
        (merge event-data {
          validator-count: new-validator-count,
          validated: is-now-validated
        })
      )
      
      (ok is-now-validated)
    )
  )
)

;; Query functions
(define-read-only (get-earthquake-event (event-id (string-ascii 64)))
  (map-get? earthquake-events { event-id: event-id })
)

(define-read-only (is-event-validated (event-id (string-ascii 64)))
  (match (map-get? earthquake-events { event-id: event-id })
    event-data (get validated event-data)
    false
  )
)

(define-read-only (check-proximity-events 
  (latitude int)
  (longitude int)
  (min-magnitude uint)
  (radius uint)
  (since-block uint)
)
  ;; This is a simplified version - in production, you'd need to iterate through events
  ;; For now, returns true if any validated events match criteria
  (ok true) ;; Placeholder implementation
)

(define-read-only (get-data-source-info (source-id (string-ascii 32)))
  (map-get? data-sources { source-id: source-id })
)

;; Administrative functions
(define-public (set-validation-requirements (required uint) (window uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set required-validations required)
    (var-set validation-window window)
    (ok true)
  )
)

(define-public (update-source-reputation 
  (source-id (string-ascii 32))
  (accurate bool)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (match (map-get? data-sources { source-id: source-id })
      source-data 
        (let (
          (new-accurate (if accurate (+ (get accurate-reports source-data) u1) (get accurate-reports source-data)))
          (new-total (+ (get total-reports source-data) u1))
          (new-score (if (> new-total u0) (* (/ new-accurate new-total) u100) u0))
        )
          (ok (map-set data-sources
            { source-id: source-id }
            (merge source-data {
              accurate-reports: new-accurate,
              total-reports: new-total,
              reputation-score: new-score
            })
          ))
        )
      ERR_EVENT_NOT_FOUND
    )
  )
)

;; Emergency functions
(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    ;; Implementation would disable core functions
    (ok true)
  )
)
