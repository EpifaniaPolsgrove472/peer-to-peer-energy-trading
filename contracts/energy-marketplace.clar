;; Energy Marketplace Contract
;; Facilitates energy trading between prosumers and consumers with real-time pricing mechanisms,
;; processes automated settlements based on smart meter data, manages energy credits and
;; renewable certificates, and implements dynamic pricing algorithms based on supply and demand.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-INVALID-PRICE (err u105))
(define-constant ERR-EXPIRED-LISTING (err u106))
(define-constant ERR-INVALID-STATUS (err u107))
(define-constant MIN-ENERGY-AMOUNT u1)
(define-constant MAX-ENERGY-AMOUNT u10000)
(define-constant MIN-PRICE-PER-KWH u1)
(define-constant MAX-PRICE-PER-KWH u1000)
(define-constant RENEWABLE-CERTIFICATE-BONUS u10)
(define-constant SETTLEMENT-PROCESSING-FEE u5)

;; Data Variables
(define-data-var next-listing-id uint u1)
(define-data-var next-order-id uint u1)
(define-data-var next-certificate-id uint u1)
(define-data-var total-energy-traded uint u0)
(define-data-var base-price-per-kwh uint u50)
(define-data-var market-demand-multiplier uint u100)
(define-data-var renewable-incentive-active bool true)

;; Data Maps
(define-map energy-listings
  { listing-id: uint }
  {
    producer: principal,
    energy-amount: uint,
    price-per-kwh: uint,
    energy-source: (string-ascii 20),
    is-renewable: bool,
    expiry-block: uint,
    status: (string-ascii 10),
    remaining-amount: uint,
    smart-meter-id: (string-ascii 32)
  }
)

(define-map energy-orders
  { order-id: uint }
  {
    consumer: principal,
    listing-id: uint,
    energy-amount: uint,
    total-price: uint,
    order-block: uint,
    status: (string-ascii 10),
    settlement-block: uint
  }
)

(define-map user-balances
  { user: principal }
  { energy-credits: uint, stx-balance: uint }
)

(define-map renewable-certificates
  { certificate-id: uint }
  {
    producer: principal,
    energy-amount: uint,
    energy-source: (string-ascii 20),
    issue-block: uint,
    status: (string-ascii 10),
    verification-hash: (string-ascii 64)
  }
)

(define-map smart-meter-data
  { meter-id: (string-ascii 32) }
  {
    owner: principal,
    last-reading: uint,
    total-production: uint,
    total-consumption: uint,
    last-update-block: uint,
    is-verified: bool
  }
)

(define-map user-statistics
  { user: principal }
  {
    total-energy-sold: uint,
    total-energy-bought: uint,
    total-earnings: uint,
    total-spent: uint,
    renewable-certificates-earned: uint
  }
)

;; Public Functions

;; Register a smart meter for energy tracking
(define-public (register-smart-meter (meter-id (string-ascii 32)))
  (let
    (
      (existing-meter (map-get? smart-meter-data { meter-id: meter-id }))
    )
    (asserts! (is-none existing-meter) ERR-ALREADY-EXISTS)
    (map-set smart-meter-data
      { meter-id: meter-id }
      {
        owner: tx-sender,
        last-reading: u0,
        total-production: u0,
        total-consumption: u0,
        last-update-block: stacks-block-height,
        is-verified: false
      }
    )
    (ok meter-id)
  )
)

;; Update smart meter reading (simulates IoT integration)
(define-public (update-meter-reading 
  (meter-id (string-ascii 32))
  (production-kwh uint)
  (consumption-kwh uint)
)
  (let
    (
      (meter-data (unwrap! (map-get? smart-meter-data { meter-id: meter-id }) ERR-NOT-FOUND))
    )
    (asserts! (is-eq (get owner meter-data) tx-sender) ERR-UNAUTHORIZED)
    (map-set smart-meter-data
      { meter-id: meter-id }
      (merge meter-data {
        last-reading: (+ production-kwh consumption-kwh),
        total-production: (+ (get total-production meter-data) production-kwh),
        total-consumption: (+ (get total-consumption meter-data) consumption-kwh),
        last-update-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Create energy listing
(define-public (create-energy-listing
  (energy-amount uint)
  (price-per-kwh uint)
  (energy-source (string-ascii 20))
  (is-renewable bool)
  (duration-blocks uint)
  (smart-meter-id (string-ascii 32))
)
  (let
    (
      (listing-id (var-get next-listing-id))
      (expiry-block (+ stacks-block-height duration-blocks))
      (meter-data (unwrap! (map-get? smart-meter-data { meter-id: smart-meter-id }) ERR-NOT-FOUND))
    )
    (asserts! (is-eq (get owner meter-data) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (and (>= energy-amount MIN-ENERGY-AMOUNT) (<= energy-amount MAX-ENERGY-AMOUNT)) ERR-INVALID-AMOUNT)
    (asserts! (and (>= price-per-kwh MIN-PRICE-PER-KWH) (<= price-per-kwh MAX-PRICE-PER-KWH)) ERR-INVALID-PRICE)
    (asserts! (> duration-blocks u0) ERR-INVALID-AMOUNT)
    
    (map-set energy-listings
      { listing-id: listing-id }
      {
        producer: tx-sender,
        energy-amount: energy-amount,
        price-per-kwh: price-per-kwh,
        energy-source: energy-source,
        is-renewable: is-renewable,
        expiry-block: expiry-block,
        status: "active",
        remaining-amount: energy-amount,
        smart-meter-id: smart-meter-id
      }
    )
    
    (var-set next-listing-id (+ listing-id u1))
    (ok listing-id)
  )
)

;; Place energy order
(define-public (place-energy-order
  (listing-id uint)
  (energy-amount uint)
)
  (let
    (
      (order-id (var-get next-order-id))
      (listing (unwrap! (map-get? energy-listings { listing-id: listing-id }) ERR-NOT-FOUND))
      (total-price (* energy-amount (get price-per-kwh listing)))
      (user-balance (default-to { energy-credits: u0, stx-balance: u0 }
                                (map-get? user-balances { user: tx-sender })))
    )
    (asserts! (is-eq (get status listing) "active") ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height (get expiry-block listing)) ERR-EXPIRED-LISTING)
    (asserts! (<= energy-amount (get remaining-amount listing)) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= (get stx-balance user-balance) total-price) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> energy-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Create order
    (map-set energy-orders
      { order-id: order-id }
      {
        consumer: tx-sender,
        listing-id: listing-id,
        energy-amount: energy-amount,
        total-price: total-price,
        order-block: stacks-block-height,
        status: "pending",
        settlement-block: u0
      }
    )
    
    ;; Update listing remaining amount
    (map-set energy-listings
      { listing-id: listing-id }
      (merge listing {
        remaining-amount: (- (get remaining-amount listing) energy-amount)
      })
    )
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance {
        stx-balance: (- (get stx-balance user-balance) total-price)
      })
    )
    
    (var-set next-order-id (+ order-id u1))
    (ok order-id)
  )
)

;; Settle energy transaction (simulates automated settlement)
(define-public (settle-energy-transaction (order-id uint))
  (let
    (
      (order (unwrap! (map-get? energy-orders { order-id: order-id }) ERR-NOT-FOUND))
      (listing (unwrap! (map-get? energy-listings { listing-id: (get listing-id order) }) ERR-NOT-FOUND))
      (producer-balance (default-to { energy-credits: u0, stx-balance: u0 }
                                   (map-get? user-balances { user: (get producer listing) })))
      (consumer-balance (default-to { energy-credits: u0, stx-balance: u0 }
                                   (map-get? user-balances { user: (get consumer order) })))
      (settlement-amount (- (get total-price order) SETTLEMENT-PROCESSING-FEE))
    )
    (asserts! (is-eq (get status order) "pending") ERR-INVALID-STATUS)
    
    ;; Update order status
    (map-set energy-orders
      { order-id: order-id }
      (merge order {
        status: "settled",
        settlement-block: stacks-block-height
      })
    )
    
    ;; Transfer payment to producer
    (map-set user-balances
      { user: (get producer listing) }
      (merge producer-balance {
        stx-balance: (+ (get stx-balance producer-balance) settlement-amount)
      })
    )
    
    ;; Award energy credits to consumer
    (map-set user-balances
      { user: (get consumer order) }
      (merge consumer-balance {
        energy-credits: (+ (get energy-credits consumer-balance) (get energy-amount order))
      })
    )
    
    ;; Update statistics
    (unwrap-panic (update-user-statistics (get producer listing) (get energy-amount order) settlement-amount true))
    (unwrap-panic (update-user-statistics (get consumer order) (get energy-amount order) (get total-price order) false))
    
    ;; Update total energy traded
    (var-set total-energy-traded (+ (var-get total-energy-traded) (get energy-amount order)))
    
    (ok true)
  )
)

;; Issue renewable energy certificate
(define-public (issue-renewable-certificate
  (energy-amount uint)
  (energy-source (string-ascii 20))
)
  (let
    (
      (certificate-id (var-get next-certificate-id))
      (verification-hash "placeholder-hash-for-verification")
    )
    (map-set renewable-certificates
      { certificate-id: certificate-id }
      {
        producer: tx-sender,
        energy-amount: energy-amount,
        energy-source: energy-source,
        issue-block: stacks-block-height,
        status: "active",
        verification-hash: verification-hash
      }
    )
    
    (var-set next-certificate-id (+ certificate-id u1))
    
    ;; Award bonus credits for renewable energy
    (let
      (
        (user-balance (default-to { energy-credits: u0, stx-balance: u0 }
                                 (map-get? user-balances { user: tx-sender })))
        (bonus-credits (/ (* energy-amount RENEWABLE-CERTIFICATE-BONUS) u100))
      )
      (map-set user-balances
        { user: tx-sender }
        (merge user-balance {
          energy-credits: (+ (get energy-credits user-balance) bonus-credits)
        })
      )
    )
    
    (ok certificate-id)
  )
)

;; Deposit STX for trading
(define-public (deposit-stx (amount uint))
  (let
    (
      (user-balance (default-to { energy-credits: u0, stx-balance: u0 }
                                (map-get? user-balances { user: tx-sender })))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance {
        stx-balance: (+ (get stx-balance user-balance) amount)
      })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get energy listing details
(define-read-only (get-energy-listing (listing-id uint))
  (map-get? energy-listings { listing-id: listing-id })
)

;; Get energy order details
(define-read-only (get-energy-order (order-id uint))
  (map-get? energy-orders { order-id: order-id })
)

;; Get user balance
(define-read-only (get-user-balance (user principal))
  (default-to { energy-credits: u0, stx-balance: u0 }
             (map-get? user-balances { user: user }))
)

;; Get renewable certificate
(define-read-only (get-renewable-certificate (certificate-id uint))
  (map-get? renewable-certificates { certificate-id: certificate-id })
)

;; Get smart meter data
(define-read-only (get-smart-meter-data (meter-id (string-ascii 32)))
  (map-get? smart-meter-data { meter-id: meter-id })
)

;; Get user statistics
(define-read-only (get-user-statistics (user principal))
  (default-to {
    total-energy-sold: u0,
    total-energy-bought: u0,
    total-earnings: u0,
    total-spent: u0,
    renewable-certificates-earned: u0
  } (map-get? user-statistics { user: user }))
)

;; Calculate dynamic price based on demand
(define-read-only (calculate-dynamic-price (base-price uint))
  (let
    (
      (demand-multiplier (var-get market-demand-multiplier))
      (adjusted-price (/ (* base-price demand-multiplier) u100))
    )
    (if (> adjusted-price MAX-PRICE-PER-KWH)
        MAX-PRICE-PER-KWH
        adjusted-price
    )
  )
)

;; Get market statistics
(define-read-only (get-market-statistics)
  {
    total-energy-traded: (var-get total-energy-traded),
    base-price-per-kwh: (var-get base-price-per-kwh),
    market-demand-multiplier: (var-get market-demand-multiplier),
    renewable-incentive-active: (var-get renewable-incentive-active),
    next-listing-id: (var-get next-listing-id),
    next-order-id: (var-get next-order-id)
  }
)

;; Private Functions

;; Update user statistics after transaction
(define-private (update-user-statistics 
  (user principal)
  (energy-amount uint)
  (amount uint)
  (is-seller bool)
)
  (let
    (
      (current-stats (default-to {
        total-energy-sold: u0,
        total-energy-bought: u0,
        total-earnings: u0,
        total-spent: u0,
        renewable-certificates-earned: u0
      } (map-get? user-statistics { user: user })))
    )
    (if is-seller
        (map-set user-statistics
          { user: user }
          (merge current-stats {
            total-energy-sold: (+ (get total-energy-sold current-stats) energy-amount),
            total-earnings: (+ (get total-earnings current-stats) amount)
          })
        )
        (map-set user-statistics
          { user: user }
          (merge current-stats {
            total-energy-bought: (+ (get total-energy-bought current-stats) energy-amount),
            total-spent: (+ (get total-spent current-stats) amount)
          })
        )
    )
    (ok true)
  )
)

