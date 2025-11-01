;; Liquidation Logic Contract
;; Grace periods and liquidation rules aligned with harvest cycles
;; Manages fair liquidation process for drought-resilient credit system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-position-not-found (err u301))
(define-constant err-not-liquidatable (err u302))
(define-constant err-grace-period-active (err u303))
(define-constant err-unauthorized (err u304))
(define-constant err-invalid-harvest-cycle (err u305))
(define-constant err-already-liquidated (err u306))
(define-constant err-invalid-parameters (err u307))
(define-constant err-liquidation-exists (err u308))

;; Liquidation parameters
(define-constant liquidation-threshold u130) ;; 130% - below this triggers liquidation
(define-constant liquidation-penalty u10) ;; 10% penalty on liquidation
(define-constant min-grace-period-blocks u2016) ;; ~2 weeks (assuming ~10min blocks)
(define-constant max-grace-period-blocks u10080) ;; ~10 weeks

;; Data Variables
(define-data-var total-liquidations uint u0)
(define-data-var total-grace-periods uint u0)
(define-data-var contract-paused bool false)

;; Data Maps

;; Store liquidation positions
(define-map liquidation-positions
  { position-id: uint }
  {
    borrower: principal,
    collateral-amount: uint,
    debt-amount: uint,
    collateral-ratio: uint,
    status: (string-ascii 20),
    created-at: uint,
    liquidated-at: uint
  }
)

;; Store grace period information
(define-map grace-periods
  { borrower: principal }
  {
    start-block: uint,
    end-block: uint,
    harvest-cycle-end: uint,
    extension-count: uint,
    active: bool,
    reason: (string-ascii 50)
  }
)

;; Store harvest cycle data
(define-map harvest-cycles
  { cycle-id: uint }
  {
    crop-type: (string-ascii 30),
    planting-start: uint,
    planting-end: uint,
    harvest-start: uint,
    harvest-end: uint,
    grace-period-blocks: uint,
    active: bool
  }
)

;; Store liquidation history
(define-map liquidation-history
  { borrower: principal, timestamp: uint }
  {
    position-id: uint,
    collateral-seized: uint,
    debt-recovered: uint,
    penalty-applied: uint,
    block-height: uint
  }
)

;; Store borrower-harvest cycle mapping
(define-map borrower-harvest-cycles
  { borrower: principal }
  {
    cycle-id: uint,
    enrolled-at: uint
  }
)

;; Counter for position IDs
(define-data-var next-position-id uint u1)

;; Private Functions

(define-private (calculate-liquidation-amount (collateral uint) (debt uint))
  (let
    (
      (penalty-amount (/ (* debt liquidation-penalty) u100))
      (total-debt (+ debt penalty-amount))
      (seize-amount (if (<= collateral total-debt) collateral total-debt))
    )
    { 
      collateral-to-seize: seize-amount,
      debt-to-recover: debt,
      penalty: penalty-amount
    }
  )
)

(define-private (is-below-liquidation-threshold (collateral uint) (debt uint))
  (if (is-eq debt u0)
    false
    (let
      (
        (ratio (/ (* collateral u100) debt))
      )
      (< ratio liquidation-threshold)
    )
  )
)

(define-private (is-in-harvest-season (cycle-id uint))
  (match (map-get? harvest-cycles { cycle-id: cycle-id })
    cycle-data
      (and 
        (>= stacks-block-height (get harvest-start cycle-data))
        (<= stacks-block-height (get harvest-end cycle-data))
      )
    false
  )
)

;; Public Functions

;; Register a harvest cycle
(define-public (register-harvest-cycle 
  (cycle-id uint)
  (crop-type (string-ascii 30))
  (planting-start uint)
  (planting-end uint)
  (harvest-start uint)
  (harvest-end uint)
  (grace-period-blocks uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= grace-period-blocks min-grace-period-blocks)
                   (<= grace-period-blocks max-grace-period-blocks)) err-invalid-parameters)
    (asserts! (< planting-end harvest-start) err-invalid-harvest-cycle)
    
    (map-set harvest-cycles
      { cycle-id: cycle-id }
      {
        crop-type: crop-type,
        planting-start: planting-start,
        planting-end: planting-end,
        harvest-start: harvest-start,
        harvest-end: harvest-end,
        grace-period-blocks: grace-period-blocks,
        active: true
      }
    )
    (ok true)
  )
)

;; Enroll borrower in harvest cycle
(define-public (enroll-in-harvest-cycle (cycle-id uint))
  (begin
    (asserts! (is-some (map-get? harvest-cycles { cycle-id: cycle-id })) err-invalid-harvest-cycle)
    (map-set borrower-harvest-cycles
      { borrower: tx-sender }
      {
        cycle-id: cycle-id,
        enrolled-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Initiate grace period
(define-public (initiate-grace-period (borrower principal) (reason (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (borrower-cycle (map-get? borrower-harvest-cycles { borrower: borrower }))
        (grace-blocks (match borrower-cycle
                        cycle-data 
                          (match (map-get? harvest-cycles { cycle-id: (get cycle-id cycle-data) })
                            harvest-data (get grace-period-blocks harvest-data)
                            min-grace-period-blocks)
                        min-grace-period-blocks))
        (harvest-end (match borrower-cycle
                       cycle-data
                         (match (map-get? harvest-cycles { cycle-id: (get cycle-id cycle-data) })
                           harvest-data (get harvest-end harvest-data)
                           (+ stacks-block-height grace-blocks))
                       (+ stacks-block-height grace-blocks)))
      )
      (map-set grace-periods
        { borrower: borrower }
        {
          start-block: stacks-block-height,
          end-block: (+ stacks-block-height grace-blocks),
          harvest-cycle-end: harvest-end,
          extension-count: u0,
          active: true,
          reason: reason
        }
      )
      (var-set total-grace-periods (+ (var-get total-grace-periods) u1))
      (ok true)
    )
  )
)

;; Extend grace period
(define-public (extend-grace-period (borrower principal) (additional-blocks uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (grace-data (unwrap! (map-get? grace-periods { borrower: borrower }) err-position-not-found))
      )
      (asserts! (get active grace-data) err-grace-period-active)
      (map-set grace-periods
        { borrower: borrower }
        (merge grace-data
          {
            end-block: (+ (get end-block grace-data) additional-blocks),
            extension-count: (+ (get extension-count grace-data) u1)
          }
        )
      )
      (ok true)
    )
  )
)

;; End grace period
(define-public (end-grace-period (borrower principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (grace-data (unwrap! (map-get? grace-periods { borrower: borrower }) err-position-not-found))
      )
      (map-set grace-periods
        { borrower: borrower }
        (merge grace-data { active: false })
      )
      (ok true)
    )
  )
)

;; Create liquidation position
(define-public (create-liquidation-position 
  (borrower principal)
  (collateral-amount uint)
  (debt-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-below-liquidation-threshold collateral-amount debt-amount) err-not-liquidatable)
    
    ;; Check if grace period is active
    (let
      (
        (grace-data (map-get? grace-periods { borrower: borrower }))
        (is-grace-active (match grace-data
                          data (and (get active data) (< stacks-block-height (get end-block data)))
                          false))
      )
      (asserts! (not is-grace-active) err-grace-period-active)
      
      (let
        (
          (position-id (var-get next-position-id))
          (ratio (if (> debt-amount u0) (/ (* collateral-amount u100) debt-amount) u0))
        )
        (map-set liquidation-positions
          { position-id: position-id }
          {
            borrower: borrower,
            collateral-amount: collateral-amount,
            debt-amount: debt-amount,
            collateral-ratio: ratio,
            status: "pending",
            created-at: stacks-block-height,
            liquidated-at: u0
          }
        )
        (var-set next-position-id (+ position-id u1))
        (ok position-id)
      )
    )
  )
)

;; Execute liquidation
(define-public (execute-liquidation (position-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (position-data (unwrap! (map-get? liquidation-positions { position-id: position-id }) err-position-not-found))
      )
      (asserts! (is-eq (get status position-data) "pending") err-already-liquidated)
      
      (let
        (
          (liquidation-calc (calculate-liquidation-amount 
                             (get collateral-amount position-data)
                             (get debt-amount position-data)))
        )
        ;; Update position status
        (map-set liquidation-positions
          { position-id: position-id }
          (merge position-data
            {
              status: "liquidated",
              liquidated-at: stacks-block-height
            }
          )
        )
        
        ;; Record liquidation history
        (map-set liquidation-history
          { borrower: (get borrower position-data), timestamp: stacks-block-height }
          {
            position-id: position-id,
            collateral-seized: (get collateral-to-seize liquidation-calc),
            debt-recovered: (get debt-to-recover liquidation-calc),
            penalty-applied: (get penalty liquidation-calc),
            block-height: stacks-block-height
          }
        )
        
        (var-set total-liquidations (+ (var-get total-liquidations) u1))
        (ok liquidation-calc)
      )
    )
  )
)

;; Cancel liquidation (during grace period extension)
(define-public (cancel-liquidation (position-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (position-data (unwrap! (map-get? liquidation-positions { position-id: position-id }) err-position-not-found))
      )
      (asserts! (is-eq (get status position-data) "pending") err-already-liquidated)
      (map-set liquidation-positions
        { position-id: position-id }
        (merge position-data { status: "cancelled" })
      )
      (ok true)
    )
  )
)

;; Update harvest cycle status
(define-public (set-harvest-cycle-active (cycle-id uint) (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      (
        (cycle-data (unwrap! (map-get? harvest-cycles { cycle-id: cycle-id }) err-invalid-harvest-cycle))
      )
      (map-set harvest-cycles
        { cycle-id: cycle-id }
        (merge cycle-data { active: active })
      )
      (ok true)
    )
  )
)

;; Toggle contract pause
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-liquidation-position (position-id uint))
  (ok (map-get? liquidation-positions { position-id: position-id }))
)

(define-read-only (get-grace-period (borrower principal))
  (ok (map-get? grace-periods { borrower: borrower }))
)

(define-read-only (get-harvest-cycle (cycle-id uint))
  (ok (map-get? harvest-cycles { cycle-id: cycle-id }))
)

(define-read-only (get-borrower-cycle (borrower principal))
  (ok (map-get? borrower-harvest-cycles { borrower: borrower }))
)

(define-read-only (get-liquidation-history (borrower principal) (timestamp uint))
  (ok (map-get? liquidation-history { borrower: borrower, timestamp: timestamp }))
)

(define-read-only (is-liquidatable (collateral uint) (debt uint))
  (ok (is-below-liquidation-threshold collateral debt))
)

(define-read-only (check-grace-period-active (borrower principal))
  (match (map-get? grace-periods { borrower: borrower })
    grace-data (ok (and (get active grace-data) (< stacks-block-height (get end-block grace-data))))
    (ok false)
  )
)

(define-read-only (get-liquidation-threshold)
  (ok liquidation-threshold)
)

(define-read-only (get-total-stats)
  (ok {
    total-liquidations: (var-get total-liquidations),
    total-grace-periods: (var-get total-grace-periods),
    next-position-id: (var-get next-position-id),
    contract-paused: (var-get contract-paused)
  })
)

(define-read-only (calculate-potential-liquidation (collateral uint) (debt uint))
  (ok (calculate-liquidation-amount collateral debt))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: liquidation-logic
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

