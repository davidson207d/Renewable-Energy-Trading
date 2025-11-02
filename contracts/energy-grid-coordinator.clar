;; Energy Grid Coordinator
;; P2P renewable energy trading platform

(define-constant err-not-authorized (err u101))
(define-constant err-not-found (err u102))
(define-constant err-insufficient-energy (err u103))

(define-data-var producer-counter uint u0)
(define-data-var trade-counter uint u0)

(define-map producers
  principal
  { capacity: uint, generated: uint, sold: uint, active: bool }
)

(define-map trades
  uint
  { seller: principal, buyer: (optional principal), energy-amount: uint, price-per-unit: uint, status: uint }
)

(define-map consumption-records
  { user: principal, period: uint }
  { amount: uint, cost: uint }
)

(define-read-only (get-producer (producer principal))
  (map-get? producers producer)
)

(define-read-only (get-trade (trade-id uint))
  (map-get? trades trade-id)
)

(define-public (register-producer (capacity uint))
  (begin
    (map-set producers tx-sender {
      capacity: capacity,
      generated: u0,
      sold: u0,
      active: true
    })
    (var-set producer-counter (+ (var-get producer-counter) u1))
    (ok true)
  )
)

(define-public (record-generation (amount uint))
  (let ((producer (unwrap! (map-get? producers tx-sender) err-not-found)))
    (map-set producers tx-sender
      (merge producer { generated: (+ (get generated producer) amount) })
    )
    (ok true)
  )
)

(define-public (create-trade-offer (energy-amount uint) (price-per-unit uint))
  (let
    ((trade-id (+ (var-get trade-counter) u1))
     (producer (unwrap! (map-get? producers tx-sender) err-not-authorized)))
    (asserts! (>= (- (get generated producer) (get sold producer)) energy-amount) err-insufficient-energy)
    (map-set trades trade-id {
      seller: tx-sender,
      buyer: none,
      energy-amount: energy-amount,
      price-per-unit: price-per-unit,
      status: u1
    })
    (var-set trade-counter trade-id)
    (ok trade-id)
  )
)

(define-public (accept-trade (trade-id uint))
  (let ((trade (unwrap! (map-get? trades trade-id) err-not-found)))
    (asserts! (is-eq (get status trade) u1) err-not-authorized)
    (map-set trades trade-id
      (merge trade { buyer: (some tx-sender), status: u2 })
    )
    (ok true)
  )
)

(define-public (settle-payment (trade-id uint))
  (let
    ((trade (unwrap! (map-get? trades trade-id) err-not-found))
     (seller-data (unwrap! (map-get? producers (get seller trade)) err-not-found)))
    (asserts! (is-eq (get status trade) u2) err-not-authorized)
    (map-set producers (get seller trade)
      (merge seller-data { sold: (+ (get sold seller-data) (get energy-amount trade)) })
    )
    (map-set trades trade-id (merge trade { status: u3 }))
    (ok true)
  )
)

(define-public (record-consumption (period uint) (amount uint) (cost uint))
  (begin
    (map-set consumption-records
      { user: tx-sender, period: period }
      { amount: amount, cost: cost }
    )
    (ok true)
  )
)
