;; Risk Pricing Contract
;; On-chain risk score updates tied to climate indices
;; Manages dynamic risk assessment for drought-resilient credit system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-risk-score (err u101))
(define-constant err-invalid-region (err u102))
(define-constant err-region-not-found (err u103))
(define-constant err-invalid-timestamp (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-oracle-not-found (err u106))

;; Risk score bounds
(define-constant min-risk-score u0)
(define-constant max-risk-score u100)

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var oracle-count uint u0)

;; Data Maps

;; Store risk scores by region
(define-map risk-scores
  { region-id: uint }
  {
    current-score: uint,
    last-updated: uint,
    update-count: uint,
    historical-average: uint
  }
)

;; Store climate indices data
(define-map climate-indices
  { region-id: uint, timestamp: uint }
  {
    temperature-index: uint,
    precipitation-index: uint,
    soil-moisture-index: uint,
    drought-severity: uint
  }
)

;; Store region information
(define-map regions
  { region-id: uint }
  {
    region-name: (string-ascii 50),
    active: bool,
    total-updates: uint,
    risk-threshold: uint
  }
)

;; Store authorized oracles
(define-map authorized-oracles
  { oracle-address: principal }
  {
    active: bool,
    updates-submitted: uint,
    last-update: uint
  }
)

;; Store risk history for analytics
(define-map risk-history
  { region-id: uint, block-height: uint }
  {
    risk-score: uint,
    timestamp: uint
  }
)

;; Private Functions

(define-private (calculate-risk-score (temp uint) (precip uint) (soil uint) (drought uint))
  (let
    (
      ;; Weight factors: temp=20%, precip=30%, soil=25%, drought=25%
      (temp-weighted (/ (* temp u20) u100))
      (precip-weighted (/ (* precip u30) u100))
      (soil-weighted (/ (* soil u25) u100))
      (drought-weighted (/ (* drought u25) u100))
      (total-score (+ (+ temp-weighted precip-weighted) (+ soil-weighted drought-weighted)))
    )
    total-score
  )
)

(define-private (update-historical-average (region-id uint) (new-score uint))
  (let
    (
      (current-data (unwrap! (map-get? risk-scores { region-id: region-id }) u0))
      (old-average (get historical-average current-data))
      (update-count (get update-count current-data))
      (new-average (/ (+ (* old-average update-count) new-score) (+ update-count u1)))
    )
    new-average
  )
)

;; Public Functions

;; Initialize a new region
(define-public (register-region (region-id uint) (region-name (string-ascii 50)) (risk-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? regions { region-id: region-id })) err-invalid-region)
    (asserts! (<= risk-threshold max-risk-score) err-invalid-risk-score)
    (map-set regions
      { region-id: region-id }
      {
        region-name: region-name,
        active: true,
        total-updates: u0,
        risk-threshold: risk-threshold
      }
    )
    (map-set risk-scores
      { region-id: region-id }
      {
        current-score: u50,
        last-updated: stacks-block-height,
        update-count: u0,
        historical-average: u50
      }
    )
    (ok true)
  )
)

;; Add authorized oracle
(define-public (add-oracle (oracle-address principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle-address: oracle-address }
      {
        active: true,
        updates-submitted: u0,
        last-update: u0
      }
    )
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (ok true)
  )
)

;; Remove oracle authorization
(define-public (remove-oracle (oracle-address principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (oracle-data (unwrap! (map-get? authorized-oracles { oracle-address: oracle-address }) err-oracle-not-found))
      )
      (map-set authorized-oracles
        { oracle-address: oracle-address }
        (merge oracle-data { active: false })
      )
      (ok true)
    )
  )
)

;; Update climate indices and risk score
(define-public (update-risk-data 
  (region-id uint) 
  (temperature-index uint) 
  (precipitation-index uint)
  (soil-moisture-index uint)
  (drought-severity uint))
  (let
    (
      (oracle-data (unwrap! (map-get? authorized-oracles { oracle-address: tx-sender }) err-unauthorized))
      (region-data (unwrap! (map-get? regions { region-id: region-id }) err-region-not-found))
      (calculated-score (calculate-risk-score temperature-index precipitation-index soil-moisture-index drought-severity))
      (new-average (update-historical-average region-id calculated-score))
    )
    (asserts! (get active oracle-data) err-unauthorized)
    (asserts! (get active region-data) err-invalid-region)
    (asserts! (<= calculated-score max-risk-score) err-invalid-risk-score)
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    
    ;; Store climate indices
    (map-set climate-indices
      { region-id: region-id, timestamp: stacks-block-height }
      {
        temperature-index: temperature-index,
        precipitation-index: precipitation-index,
        soil-moisture-index: soil-moisture-index,
        drought-severity: drought-severity
      }
    )
    
    ;; Update risk scores
    (let
      (
        (current-risk (unwrap! (map-get? risk-scores { region-id: region-id }) err-region-not-found))
      )
      (map-set risk-scores
        { region-id: region-id }
        {
          current-score: calculated-score,
          last-updated: stacks-block-height,
          update-count: (+ (get update-count current-risk) u1),
          historical-average: new-average
        }
      )
    )
    
    ;; Store in history
    (map-set risk-history
      { region-id: region-id, block-height: stacks-block-height }
      {
        risk-score: calculated-score,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update region stats
    (map-set regions
      { region-id: region-id }
      (merge region-data { total-updates: (+ (get total-updates region-data) u1) })
    )
    
    ;; Update oracle stats
    (map-set authorized-oracles
      { oracle-address: tx-sender }
      (merge oracle-data 
        { 
          updates-submitted: (+ (get updates-submitted oracle-data) u1),
          last-update: stacks-block-height
        }
      )
    )
    
    (ok calculated-score)
  )
)

;; Toggle contract pause state
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Update region active status
(define-public (set-region-active (region-id uint) (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (region-data (unwrap! (map-get? regions { region-id: region-id }) err-region-not-found))
      )
      (map-set regions
        { region-id: region-id }
        (merge region-data { active: active })
      )
      (ok true)
    )
  )
)

;; Read-only Functions

;; Get current risk score for a region
(define-read-only (get-risk-score (region-id uint))
  (ok (map-get? risk-scores { region-id: region-id }))
)

;; Get climate indices for a region at specific timestamp
(define-read-only (get-climate-data (region-id uint) (timestamp uint))
  (ok (map-get? climate-indices { region-id: region-id, timestamp: timestamp }))
)

;; Get region information
(define-read-only (get-region-info (region-id uint))
  (ok (map-get? regions { region-id: region-id }))
)

;; Get oracle information
(define-read-only (get-oracle-info (oracle-address principal))
  (ok (map-get? authorized-oracles { oracle-address: oracle-address }))
)

;; Get historical risk score
(define-read-only (get-historical-risk (region-id uint) (block-height-val uint))
  (ok (map-get? risk-history { region-id: region-id, block-height: block-height-val }))
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Get total oracle count
(define-read-only (get-oracle-count)
  (ok (var-get oracle-count))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: risk-pricing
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

