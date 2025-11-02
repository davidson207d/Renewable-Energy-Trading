;; Energy Market Coordinator Smart Contract
;; Manages peer-to-peer renewable energy trading within local communities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-invalid-price (err u105))
(define-constant err-unauthorized (err u106))
(define-constant err-listing-expired (err u107))
(define-constant err-order-not-active (err u108))
(define-constant err-invalid-zone (err u109))

;; Data Variables
(define-data-var listing-nonce uint u0)
(define-data-var order-nonce uint u0)
(define-data-var transaction-nonce uint u0)
(define-data-var min-price uint u10) ;; minimum price per kWh in micro-STX
(define-data-var max-price uint u10000) ;; maximum price per kWh in micro-STX

;; Data Maps

;; Producer registry
(define-map producers
  principal
  {
    capacity: uint,          ;; Maximum kWh production capacity
    zone: (string-ascii 50), ;; Geographic zone identifier
    verified: bool,          ;; Verification status
    total-sold: uint,        ;; Total energy sold (kWh)
    reputation: uint         ;; Reputation score (0-100)
  }
)

;; Consumer registry
(define-map consumers
  principal
  {
    zone: (string-ascii 50),     ;; Geographic zone identifier
    total-purchased: uint,        ;; Total energy purchased (kWh)
    active: bool                  ;; Account status
  }
)

;; Energy listings (sell orders)
(define-map energy-listings
  uint
  {
    producer: principal,
    amount: uint,                ;; kWh available
    price-per-kwh: uint,         ;; Price in micro-STX
    zone: (string-ascii 50),     ;; Location zone
    expiry-block: uint,          ;; Block height when listing expires
    active: bool                 ;; Listing status
  }
)

;; Purchase orders (buy requests)
(define-map purchase-orders
  uint
  {
    consumer: principal,
    amount: uint,                ;; kWh requested
    max-price: uint,             ;; Maximum price per kWh
    zone: (string-ascii 50),     ;; Preferred zone
    expiry-block: uint,          ;; Block height when order expires
    active: bool                 ;; Order status
  }
)

;; Transaction records
(define-map transactions
  uint
  {
    producer: principal,
    consumer: principal,
    amount: uint,                ;; kWh traded
    price-per-kwh: uint,
    total-cost: uint,
    block-height: uint,
    settled: bool
  }
)

;; Grid zone metrics
(define-map grid-zones
  (string-ascii 50)
  {
    total-supply: uint,          ;; Available kWh
    total-demand: uint,          ;; Requested kWh
    avg-price: uint,             ;; Average market price
    active-producers: uint,
    active-consumers: uint
  }
)

;; Read-only functions

(define-read-only (get-producer (producer principal))
  (map-get? producers producer)
)

(define-read-only (get-consumer (consumer principal))
  (map-get? consumers consumer)
)

(define-read-only (get-listing (listing-id uint))
  (map-get? energy-listings listing-id)
)

(define-read-only (get-order (order-id uint))
  (map-get? purchase-orders order-id)
)

(define-read-only (get-transaction (tx-id uint))
  (map-get? transactions tx-id)
)

(define-read-only (get-zone-metrics (zone (string-ascii 50)))
  (map-get? grid-zones zone)
)

(define-read-only (get-market-price (zone (string-ascii 50)))
  (ok (default-to u100 
    (get avg-price (map-get? grid-zones zone))))
)

(define-read-only (get-listing-nonce)
  (ok (var-get listing-nonce))
)

(define-read-only (get-order-nonce)
  (ok (var-get order-nonce))
)

(define-read-only (get-transaction-nonce)
  (ok (var-get transaction-nonce))
)

;; Public functions

;; Register as energy producer
(define-public (register-producer (capacity uint) (zone (string-ascii 50)))
  (let
    ((existing-producer (map-get? producers tx-sender)))
    (asserts! (is-none existing-producer) err-already-registered)
    (asserts! (> capacity u0) err-invalid-amount)
    (ok (map-set producers tx-sender
      {
        capacity: capacity,
        zone: zone,
        verified: false,
        total-sold: u0,
        reputation: u50
      }
    ))
  )
)

;; Register as energy consumer
(define-public (register-consumer (zone (string-ascii 50)))
  (let
    ((existing-consumer (map-get? consumers tx-sender)))
    (asserts! (is-none existing-consumer) err-already-registered)
    (ok (map-set consumers tx-sender
      {
        zone: zone,
        total-purchased: u0,
        active: true
      }
    ))
  )
)

;; List energy for sale
(define-public (list-energy (amount uint) (price-per-kwh uint) (duration uint))
  (let
    (
      (producer-data (unwrap! (map-get? producers tx-sender) err-not-found))
      (listing-id (var-get listing-nonce))
      (expiry (+ block-height duration))
    )
    (asserts! (get verified producer-data) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= price-per-kwh (var-get min-price)) err-invalid-price)
    (asserts! (<= price-per-kwh (var-get max-price)) err-invalid-price)
    
    (map-set energy-listings listing-id
      {
        producer: tx-sender,
        amount: amount,
        price-per-kwh: price-per-kwh,
        zone: (get zone producer-data),
        expiry-block: expiry,
        active: true
      }
    )
    
    ;; Update zone metrics
    (update-zone-supply (get zone producer-data) amount true)
    
    (var-set listing-nonce (+ listing-id u1))
    (ok listing-id)
  )
)

;; Place purchase order
(define-public (place-order (amount uint) (maximum-price uint) (duration uint))
  (let
    (
      (consumer-data (unwrap! (map-get? consumers tx-sender) err-not-found))
      (order-id (var-get order-nonce))
      (expiry (+ block-height duration))
    )
    (asserts! (get active consumer-data) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> maximum-price u0) err-invalid-price)
    
    (map-set purchase-orders order-id
      {
        consumer: tx-sender,
        amount: amount,
        max-price: maximum-price,
        zone: (get zone consumer-data),
        expiry-block: expiry,
        active: true
      }
    )
    
    ;; Update zone metrics
    (update-zone-demand (get zone consumer-data) amount true)
    
    (var-set order-nonce (+ order-id u1))
    (ok order-id)
  )
)

;; Match and execute trade
(define-public (execute-trade (listing-id uint) (order-id uint) (trade-amount uint))
  (let
    (
      (listing (unwrap! (map-get? energy-listings listing-id) err-not-found))
      (order (unwrap! (map-get? purchase-orders order-id) err-not-found))
      (tx-id (var-get transaction-nonce))
      (total-cost (* trade-amount (get price-per-kwh listing)))
    )
    ;; Validate listing and order
    (asserts! (get active listing) err-listing-expired)
    (asserts! (get active order) err-order-not-active)
    (asserts! (<= block-height (get expiry-block listing)) err-listing-expired)
    (asserts! (<= block-height (get expiry-block order)) err-order-not-active)
    (asserts! (is-eq (get zone listing) (get zone order)) err-invalid-zone)
    
    ;; Validate amounts and prices
    (asserts! (> trade-amount u0) err-invalid-amount)
    (asserts! (<= trade-amount (get amount listing)) err-invalid-amount)
    (asserts! (<= trade-amount (get amount order)) err-invalid-amount)
    (asserts! (<= (get price-per-kwh listing) (get max-price order)) err-invalid-price)
    
    ;; Transfer payment from consumer to producer
    (try! (stx-transfer? total-cost (get consumer order) (get producer listing)))
    
    ;; Record transaction
    (map-set transactions tx-id
      {
        producer: (get producer listing),
        consumer: (get consumer order),
        amount: trade-amount,
        price-per-kwh: (get price-per-kwh listing),
        total-cost: total-cost,
        block-height: block-height,
        settled: true
      }
    )
    
    ;; Update listing
    (map-set energy-listings listing-id
      (merge listing {
        amount: (- (get amount listing) trade-amount),
        active: (> (- (get amount listing) trade-amount) u0)
      })
    )
    
    ;; Update order
    (map-set purchase-orders order-id
      (merge order {
        amount: (- (get amount order) trade-amount),
        active: (> (- (get amount order) trade-amount) u0)
      })
    )
    
    ;; Update producer stats
    (update-producer-stats (get producer listing) trade-amount)
    
    ;; Update consumer stats
    (update-consumer-stats (get consumer order) trade-amount)
    
    (var-set transaction-nonce (+ tx-id u1))
    (ok tx-id)
  )
)

;; Cancel energy listing
(define-public (cancel-listing (listing-id uint))
  (let
    ((listing (unwrap! (map-get? energy-listings listing-id) err-not-found)))
    (asserts! (is-eq tx-sender (get producer listing)) err-unauthorized)
    (asserts! (get active listing) err-listing-expired)
    
    ;; Update zone metrics
    (update-zone-supply (get zone listing) (get amount listing) false)
    
    (ok (map-set energy-listings listing-id
      (merge listing { active: false })
    ))
  )
)

;; Cancel purchase order
(define-public (cancel-order (order-id uint))
  (let
    ((order (unwrap! (map-get? purchase-orders order-id) err-not-found)))
    (asserts! (is-eq tx-sender (get consumer order)) err-unauthorized)
    (asserts! (get active order) err-order-not-active)
    
    ;; Update zone metrics
    (update-zone-demand (get zone order) (get amount order) false)
    
    (ok (map-set purchase-orders order-id
      (merge order { active: false })
    ))
  )
)

;; Administrative functions

;; Verify producer
(define-public (verify-producer (producer principal))
  (let
    ((producer-data (unwrap! (map-get? producers producer) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set producers producer
      (merge producer-data { verified: true })
    ))
  )
)

;; Update price limits
(define-public (update-price-limits (new-min uint) (new-max uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< new-min new-max) err-invalid-price)
    (var-set min-price new-min)
    (var-set max-price new-max)
    (ok true)
  )
)

;; Private helper functions

(define-private (update-zone-supply (zone (string-ascii 50)) (amount uint) (add bool))
  (let
    (
      (zone-data (default-to 
        { total-supply: u0, total-demand: u0, avg-price: u100, 
          active-producers: u0, active-consumers: u0 }
        (map-get? grid-zones zone)))
    )
    (map-set grid-zones zone
      (merge zone-data {
        total-supply: (if add 
          (+ (get total-supply zone-data) amount)
          (- (get total-supply zone-data) amount))
      })
    )
  )
)

(define-private (update-zone-demand (zone (string-ascii 50)) (amount uint) (add bool))
  (let
    (
      (zone-data (default-to 
        { total-supply: u0, total-demand: u0, avg-price: u100, 
          active-producers: u0, active-consumers: u0 }
        (map-get? grid-zones zone)))
    )
    (map-set grid-zones zone
      (merge zone-data {
        total-demand: (if add 
          (+ (get total-demand zone-data) amount)
          (- (get total-demand zone-data) amount))
      })
    )
  )
)

(define-private (update-producer-stats (producer principal) (amount uint))
  (let
    ((producer-data (unwrap-panic (map-get? producers producer))))
    (map-set producers producer
      (merge producer-data {
        total-sold: (+ (get total-sold producer-data) amount),
        reputation: (min u100 (+ (get reputation producer-data) u1))
      })
    )
  )
)

(define-private (update-consumer-stats (consumer principal) (amount uint))
  (let
    ((consumer-data (unwrap-panic (map-get? consumers consumer))))
    (map-set consumers consumer
      (merge consumer-data {
        total-purchased: (+ (get total-purchased consumer-data) amount)
      })
    )
  )
)

(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

