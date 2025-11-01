;; Credit Facility Contract
;; Revolving credit with collateralization via crop tokens
;; Provides flexible credit lines for farmers with dynamic interest rates

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-insufficient-collateral (err u201))
(define-constant err-credit-line-not-found (err u202))
(define-constant err-insufficient-credit (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-unauthorized (err u205))
(define-constant err-credit-line-exists (err u206))
(define-constant err-repayment-exceeds-debt (err u207))
(define-constant err-contract-paused (err u208))
(define-constant err-withdrawal-exceeds-collateral (err u209))

;; Collateral and credit parameters
(define-constant min-collateral-ratio u150) ;; 150% collateralization
(define-constant base-interest-rate u500) ;; 5% base rate (in basis points)
(define-constant max-interest-rate u2000) ;; 20% max rate

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-credit-lines uint u0)
(define-data-var total-borrowed uint u0)
(define-data-var total-collateral uint u0)

;; Data Maps

;; Store credit line information
(define-map credit-lines
  { borrower: principal }
  {
    credit-limit: uint,
    borrowed-amount: uint,
    collateral-amount: uint,
    interest-rate: uint,
    last-update: uint,
    total-borrowed: uint,
    total-repaid: uint,
    active: bool
  }
)

;; Store crop token balances (collateral)
(define-map crop-token-balances
  { owner: principal }
  {
    balance: uint,
    locked: uint,
    token-type: (string-ascii 20)
  }
)

;; Store borrowing history
(define-map borrow-history
  { borrower: principal, timestamp: uint }
  {
    amount: uint,
    interest-rate: uint,
    block-height: uint
  }
)

;; Store repayment history
(define-map repayment-history
  { borrower: principal, timestamp: uint }
  {
    amount: uint,
    remaining-debt: uint,
    block-height: uint
  }
)

;; Store interest accrual data
(define-map interest-accrual
  { borrower: principal }
  {
    accrued-interest: uint,
    last-accrual-block: uint
  }
)

;; Private Functions

(define-private (calculate-credit-limit (collateral-amount uint))
  (/ (* collateral-amount u100) min-collateral-ratio)
)

(define-private (calculate-interest (principal-amount uint) (rate uint) (blocks uint))
  (let
    (
      ;; Simplified interest calculation: (principal * rate * blocks) / (10000 * blocks-per-year)
      ;; Assuming ~52560 blocks per year on Stacks
      (interest (/ (* (* principal-amount rate) blocks) (* u10000 u52560)))
    )
    interest
  )
)

(define-private (check-collateral-ratio (borrower principal))
  (let
    (
      (credit-data (unwrap! (map-get? credit-lines { borrower: borrower }) false))
      (collateral (get collateral-amount credit-data))
      (borrowed (get borrowed-amount credit-data))
      (current-ratio (if (> borrowed u0)
                       (/ (* collateral u100) borrowed)
                       u999))
    )
    (>= current-ratio min-collateral-ratio)
  )
)

;; Public Functions

;; Open a new credit line
(define-public (open-credit-line (initial-collateral uint) (token-type (string-ascii 20)))
  (begin
    (asserts! (> initial-collateral u0) err-invalid-amount)
    (asserts! (is-none (map-get? credit-lines { borrower: tx-sender })) err-credit-line-exists)
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    
    (let
      (
        (credit-limit (calculate-credit-limit initial-collateral))
      )
      ;; Store crop token balance
      (map-set crop-token-balances
        { owner: tx-sender }
        {
          balance: initial-collateral,
          locked: initial-collateral,
          token-type: token-type
        }
      )
      
      ;; Create credit line
      (map-set credit-lines
        { borrower: tx-sender }
        {
          credit-limit: credit-limit,
          borrowed-amount: u0,
          collateral-amount: initial-collateral,
          interest-rate: base-interest-rate,
          last-update: stacks-block-height,
          total-borrowed: u0,
          total-repaid: u0,
          active: true
        }
      )
      
      ;; Initialize interest accrual
      (map-set interest-accrual
        { borrower: tx-sender }
        {
          accrued-interest: u0,
          last-accrual-block: stacks-block-height
        }
      )
      
      (var-set total-credit-lines (+ (var-get total-credit-lines) u1))
      (var-set total-collateral (+ (var-get total-collateral) initial-collateral))
      (ok credit-limit)
    )
  )
)

;; Add collateral to existing credit line
(define-public (add-collateral (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (let
      (
        (credit-data (unwrap! (map-get? credit-lines { borrower: tx-sender }) err-credit-line-not-found))
        (token-data (unwrap! (map-get? crop-token-balances { owner: tx-sender }) err-credit-line-not-found))
        (new-collateral (+ (get collateral-amount credit-data) amount))
        (new-credit-limit (calculate-credit-limit new-collateral))
      )
      (asserts! (get active credit-data) err-unauthorized)
      
      ;; Update crop token balance
      (map-set crop-token-balances
        { owner: tx-sender }
        {
          balance: (+ (get balance token-data) amount),
          locked: (+ (get locked token-data) amount),
          token-type: (get token-type token-data)
        }
      )
      
      ;; Update credit line
      (map-set credit-lines
        { borrower: tx-sender }
        (merge credit-data
          {
            collateral-amount: new-collateral,
            credit-limit: new-credit-limit,
            last-update: stacks-block-height
          }
        )
      )
      
      (var-set total-collateral (+ (var-get total-collateral) amount))
      (ok new-credit-limit)
    )
  )
)

;; Borrow against credit line
(define-public (borrow (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    
    (let
      (
        (credit-data (unwrap! (map-get? credit-lines { borrower: tx-sender }) err-credit-line-not-found))
        (available-credit (- (get credit-limit credit-data) (get borrowed-amount credit-data)))
        (new-borrowed (+ (get borrowed-amount credit-data) amount))
      )
      (asserts! (get active credit-data) err-unauthorized)
      (asserts! (<= amount available-credit) err-insufficient-credit)
      
      ;; Update credit line
      (map-set credit-lines
        { borrower: tx-sender }
        (merge credit-data
          {
            borrowed-amount: new-borrowed,
            total-borrowed: (+ (get total-borrowed credit-data) amount),
            last-update: stacks-block-height
          }
        )
      )
      
      ;; Record borrow history
      (map-set borrow-history
        { borrower: tx-sender, timestamp: stacks-block-height }
        {
          amount: amount,
          interest-rate: (get interest-rate credit-data),
          block-height: stacks-block-height
        }
      )
      
      (var-set total-borrowed (+ (var-get total-borrowed) amount))
      (ok new-borrowed)
    )
  )
)

;; Repay borrowed amount
(define-public (repay (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    
    (let
      (
        (credit-data (unwrap! (map-get? credit-lines { borrower: tx-sender }) err-credit-line-not-found))
        (current-debt (get borrowed-amount credit-data))
      )
      (asserts! (<= amount current-debt) err-repayment-exceeds-debt)
      
      (let
        (
          (new-borrowed (- current-debt amount))
        )
        ;; Update credit line
        (map-set credit-lines
          { borrower: tx-sender }
          (merge credit-data
            {
              borrowed-amount: new-borrowed,
              total-repaid: (+ (get total-repaid credit-data) amount),
              last-update: stacks-block-height
            }
          )
        )
        
        ;; Record repayment history
        (map-set repayment-history
          { borrower: tx-sender, timestamp: stacks-block-height }
          {
            amount: amount,
            remaining-debt: new-borrowed,
            block-height: stacks-block-height
          }
        )
        
        (var-set total-borrowed (- (var-get total-borrowed) amount))
        (ok new-borrowed)
      )
    )
  )
)

;; Withdraw collateral (only if debt allows)
(define-public (withdraw-collateral (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    
    (let
      (
        (credit-data (unwrap! (map-get? credit-lines { borrower: tx-sender }) err-credit-line-not-found))
        (token-data (unwrap! (map-get? crop-token-balances { owner: tx-sender }) err-credit-line-not-found))
        (new-collateral (- (get collateral-amount credit-data) amount))
        (new-credit-limit (calculate-credit-limit new-collateral))
        (current-debt (get borrowed-amount credit-data))
      )
      (asserts! (<= amount (get locked token-data)) err-withdrawal-exceeds-collateral)
      (asserts! (or (is-eq current-debt u0) 
                    (>= (/ (* new-collateral u100) current-debt) min-collateral-ratio))
                err-insufficient-collateral)
      
      ;; Update crop token balance
      (map-set crop-token-balances
        { owner: tx-sender }
        {
          balance: (- (get balance token-data) amount),
          locked: (- (get locked token-data) amount),
          token-type: (get token-type token-data)
        }
      )
      
      ;; Update credit line
      (map-set credit-lines
        { borrower: tx-sender }
        (merge credit-data
          {
            collateral-amount: new-collateral,
            credit-limit: new-credit-limit,
            last-update: stacks-block-height
          }
        )
      )
      
      (var-set total-collateral (- (var-get total-collateral) amount))
      (ok new-collateral)
    )
  )
)

;; Update interest rate (admin only)
(define-public (update-interest-rate (borrower principal) (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate max-interest-rate) err-invalid-amount)
    
    (let
      (
        (credit-data (unwrap! (map-get? credit-lines { borrower: borrower }) err-credit-line-not-found))
      )
      (map-set credit-lines
        { borrower: borrower }
        (merge credit-data { interest-rate: new-rate, last-update: stacks-block-height })
      )
      (ok true)
    )
  )
)

;; Close credit line (must have zero debt)
(define-public (close-credit-line)
  (let
    (
      (credit-data (unwrap! (map-get? credit-lines { borrower: tx-sender }) err-credit-line-not-found))
    )
    (asserts! (is-eq (get borrowed-amount credit-data) u0) err-insufficient-credit)
    (map-set credit-lines
      { borrower: tx-sender }
      (merge credit-data { active: false })
    )
    (ok true)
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

(define-read-only (get-credit-line (borrower principal))
  (ok (map-get? credit-lines { borrower: borrower }))
)

(define-read-only (get-collateral-balance (owner principal))
  (ok (map-get? crop-token-balances { owner: owner }))
)

(define-read-only (get-borrow-history (borrower principal) (timestamp uint))
  (ok (map-get? borrow-history { borrower: borrower, timestamp: timestamp }))
)

(define-read-only (get-repayment-history (borrower principal) (timestamp uint))
  (ok (map-get? repayment-history { borrower: borrower, timestamp: timestamp }))
)

(define-read-only (get-available-credit (borrower principal))
  (match (map-get? credit-lines { borrower: borrower })
    credit-data (ok (- (get credit-limit credit-data) (get borrowed-amount credit-data)))
    (ok u0)
  )
)

(define-read-only (get-collateral-ratio (borrower principal))
  (match (map-get? credit-lines { borrower: borrower })
    credit-data 
      (if (> (get borrowed-amount credit-data) u0)
        (ok (/ (* (get collateral-amount credit-data) u100) (get borrowed-amount credit-data)))
        (ok u999))
    (ok u0)
  )
)

(define-read-only (get-total-stats)
  (ok {
    total-credit-lines: (var-get total-credit-lines),
    total-borrowed: (var-get total-borrowed),
    total-collateral: (var-get total-collateral),
    contract-paused: (var-get contract-paused)
  })
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: credit-facility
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

