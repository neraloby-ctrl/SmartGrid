;; Smart City Energy Grid Contract
;; Manages decentralized energy distribution and demand balancing for urban infrastructure

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-capacity (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-invalid-zone (err u106))
(define-constant err-invalid-price (err u107))
(define-constant err-grid-overload (err u108))
(define-constant err-producer-inactive (err u109))
(define-constant err-invalid-capacity (err u110))

;; Pricing tiers based on grid load percentage
(define-constant base-price u100)
(define-constant low-load-threshold u30)
(define-constant medium-load-threshold u60)
(define-constant high-load-threshold u85)
(define-constant critical-load-threshold u95)

;; Data Variables
(define-data-var grid-operator principal contract-owner)
(define-data-var total-capacity uint u0)
(define-data-var total-production uint u0)
(define-data-var total-consumption uint u0)
(define-data-var base-energy-price uint base-price)
(define-data-var emergency-mode bool false)
(define-data-var grid-efficiency uint u95)
(define-data-var peak-demand uint u0)
(define-data-var reserve-threshold uint u20)

;; Data Maps
(define-map energy-producers
  principal
  {
    capacity: uint,
    current-output: uint,
    total-produced: uint,
    energy-type: (string-ascii 20),
    active: bool,
    registration-height: uint,
    reliability-score: uint
  }
)

(define-map zone-consumption
  (string-ascii 30)
  {
    current-demand: uint,
    total-consumed: uint,
    peak-demand: uint,
    zone-population: uint,
    priority-level: uint
  }
)

(define-map producer-performance
  principal
  {
    uptime-blocks: uint,
    downtime-blocks: uint,
    maintenance-count: uint,
    last-update-height: uint
  }
)

(define-map zone-pricing
  (string-ascii 30)
  {
    current-price: uint,
    discount-multiplier: uint,
    surge-multiplier: uint
  }
)

(define-map energy-transactions
  uint
  {
    producer: principal,
    zone: (string-ascii 30),
    amount: uint,
    price: uint,
    timestamp: uint
  }
)

(define-data-var transaction-nonce uint u0)

;; Private Functions

(define-private (calculate-grid-load)
  (let
    (
      (capacity (var-get total-capacity))
      (consumption (var-get total-consumption))
    )
    (if (is-eq capacity u0)
      u0
      (/ (* consumption u100) capacity)
    )
  )
)

(define-private (calculate-dynamic-price (load-percentage uint))
  (let
    (
      (base (var-get base-energy-price))
    )
    (if (<= load-percentage low-load-threshold)
      (/ (* base u80) u100)
      (if (<= load-percentage medium-load-threshold)
        base
        (if (<= load-percentage high-load-threshold)
          (/ (* base u150) u100)
          (if (<= load-percentage critical-load-threshold)
            (/ (* base u200) u100)
            (/ (* base u300) u100)
          )
        )
      )
    )
  )
)

(define-private (update-grid-metrics-internal)
  (let
    (
      (current-load (calculate-grid-load))
      (current-consumption (var-get total-consumption))
      (current-peak (var-get peak-demand))
    )
    (begin
      (if (> current-consumption current-peak)
        (var-set peak-demand current-consumption)
        true
      )
      current-load
    )
  )
)

(define-private (check-grid-stability)
  (let
    (
      (load (calculate-grid-load))
      (reserve (var-get reserve-threshold))
    )
    (if (>= load (- u100 reserve))
      (begin
        (var-set emergency-mode true)
        false
      )
      (begin
        (var-set emergency-mode false)
        true
      )
    )
  )
)

;; Public Functions - Grid Operator Management

(define-public (set-grid-operator (new-operator principal))
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-owner-only)
    (ok (var-set grid-operator new-operator))
  )
)

(define-public (register-producer (producer principal) (capacity uint) (energy-type (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (asserts! (> capacity u0) err-invalid-capacity)
    (asserts! (is-none (map-get? energy-producers producer)) err-already-exists)
    (map-set energy-producers
      producer
      {
        capacity: capacity,
        current-output: u0,
        total-produced: u0,
        energy-type: energy-type,
        active: true,
        registration-height: stacks-block-height,
        reliability-score: u100
      }
    )
    (map-set producer-performance
      producer
      {
        uptime-blocks: u0,
        downtime-blocks: u0,
        maintenance-count: u0,
        last-update-height: stacks-block-height
      }
    )
    (var-set total-capacity (+ (var-get total-capacity) capacity))
    (ok true)
  )
)

(define-public (update-producer-status (producer principal) (active bool))
  (let
    (
      (producer-data (unwrap! (map-get? energy-producers producer) err-not-found))
    )
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (map-set energy-producers
      producer
      (merge producer-data { active: active })
    )
    (ok true)
  )
)

(define-public (update-producer-capacity (producer principal) (new-capacity uint))
  (let
    (
      (producer-data (unwrap! (map-get? energy-producers producer) err-not-found))
      (old-capacity (get capacity producer-data))
    )
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (asserts! (> new-capacity u0) err-invalid-capacity)
    (var-set total-capacity (+ (- (var-get total-capacity) old-capacity) new-capacity))
    (map-set energy-producers
      producer
      (merge producer-data { capacity: new-capacity })
    )
    (ok true)
  )
)

;; Public Functions - Energy Production

(define-public (report-production (amount uint))
  (let
    (
      (producer-data (unwrap! (map-get? energy-producers tx-sender) err-not-found))
      (performance (unwrap! (map-get? producer-performance tx-sender) err-not-found))
    )
    (asserts! (get active producer-data) err-producer-inactive)
    (asserts! (<= amount (get capacity producer-data)) err-insufficient-capacity)
    (asserts! (> amount u0) err-invalid-amount)
    (map-set energy-producers
      tx-sender
      (merge producer-data
        {
          current-output: amount,
          total-produced: (+ (get total-produced producer-data) amount)
        }
      )
    )
    (map-set producer-performance
      tx-sender
      (merge performance
        {
          uptime-blocks: (+ (get uptime-blocks performance) u1),
          last-update-height: stacks-block-height
        }
      )
    )
    (var-set total-production (+ (var-get total-production) amount))
    (update-grid-metrics-internal)
    (ok amount)
  )
)

;; Public Functions - Zone Management

(define-public (register-zone (zone-id (string-ascii 30)) (population uint) (priority uint))
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (asserts! (is-none (map-get? zone-consumption zone-id)) err-already-exists)
    (map-set zone-consumption
      zone-id
      {
        current-demand: u0,
        total-consumed: u0,
        peak-demand: u0,
        zone-population: population,
        priority-level: priority
      }
    )
    (map-set zone-pricing
      zone-id
      {
        current-price: (var-get base-energy-price),
        discount-multiplier: u100,
        surge-multiplier: u100
      }
    )
    (ok true)
  )
)

(define-public (report-consumption (zone-id (string-ascii 30)) (amount uint))
  (let
    (
      (zone-data (unwrap! (map-get? zone-consumption zone-id) err-invalid-zone))
      (current-load (calculate-grid-load))
      (new-consumption (+ (var-get total-consumption) amount))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (check-grid-stability) err-grid-overload)
    (map-set zone-consumption
      zone-id
      {
        current-demand: amount,
        total-consumed: (+ (get total-consumed zone-data) amount),
        peak-demand: (if (> amount (get peak-demand zone-data)) amount (get peak-demand zone-data)),
        zone-population: (get zone-population zone-data),
        priority-level: (get priority-level zone-data)
      }
    )
    (var-set total-consumption new-consumption)
    (let
      (
        (new-load (calculate-grid-load))
        (new-price (calculate-dynamic-price new-load))
        (pricing (unwrap! (map-get? zone-pricing zone-id) err-invalid-zone))
      )
      (map-set zone-pricing
        zone-id
        (merge pricing { current-price: new-price })
      )
    )
    (update-grid-metrics-internal)
    (ok amount)
  )
)

(define-public (update-zone-priority (zone-id (string-ascii 30)) (new-priority uint))
  (let
    (
      (zone-data (unwrap! (map-get? zone-consumption zone-id) err-invalid-zone))
    )
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (map-set zone-consumption
      zone-id
      (merge zone-data { priority-level: new-priority })
    )
    (ok true)
  )
)

;; Public Functions - Pricing

(define-public (set-base-price (new-price uint))
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (asserts! (> new-price u0) err-invalid-price)
    (ok (var-set base-energy-price new-price))
  )
)

(define-public (set-zone-multipliers (zone-id (string-ascii 30)) (discount uint) (surge uint))
  (let
    (
      (pricing (unwrap! (map-get? zone-pricing zone-id) err-invalid-zone))
    )
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (map-set zone-pricing
      zone-id
      (merge pricing
        {
          discount-multiplier: discount,
          surge-multiplier: surge
        }
      )
    )
    (ok true)
  )
)

;; Public Functions - Emergency Controls

(define-public (toggle-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (ok (var-set emergency-mode (not (var-get emergency-mode))))
  )
)

(define-public (set-reserve-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get grid-operator)) err-unauthorized)
    (asserts! (and (> new-threshold u0) (< new-threshold u50)) err-invalid-amount)
    (ok (var-set reserve-threshold new-threshold))
  )
)

;; Read-Only Functions

(define-read-only (get-grid-operator)
  (ok (var-get grid-operator))
)

(define-read-only (get-producer-info (producer principal))
  (ok (map-get? energy-producers producer))
)

(define-read-only (get-producer-performance (producer principal))
  (ok (map-get? producer-performance producer))
)

(define-read-only (get-zone-info (zone-id (string-ascii 30)))
  (ok (map-get? zone-consumption zone-id))
)

(define-read-only (get-zone-pricing (zone-id (string-ascii 30)))
  (ok (map-get? zone-pricing zone-id))
)

(define-read-only (get-grid-status)
  (ok {
    total-capacity: (var-get total-capacity),
    total-production: (var-get total-production),
    total-consumption: (var-get total-consumption),
    grid-load: (calculate-grid-load),
    base-price: (var-get base-energy-price),
    current-price: (calculate-dynamic-price (calculate-grid-load)),
    emergency-mode: (var-get emergency-mode),
    grid-efficiency: (var-get grid-efficiency),
    peak-demand: (var-get peak-demand),
    reserve-threshold: (var-get reserve-threshold)
  })
)

(define-read-only (get-current-load-percentage)
  (ok (calculate-grid-load))
)

(define-read-only (get-current-energy-price)
  (ok (calculate-dynamic-price (calculate-grid-load)))
)

(define-read-only (calculate-zone-cost (zone-id (string-ascii 30)) (amount uint))
  (let
    (
      (pricing (unwrap! (map-get? zone-pricing zone-id) err-invalid-zone))
      (base-cost (* amount (get current-price pricing)))
      (discount (get discount-multiplier pricing))
      (surge (get surge-multiplier pricing))
    )
    (ok (/ (* base-cost (* discount surge)) u10000))
  )
)

(define-read-only (get-grid-balance)
  (let
    (
      (capacity (var-get total-capacity))
      (consumption (var-get total-consumption))
    )
    (ok {
      surplus: (if (> capacity consumption) (- capacity consumption) u0),
      deficit: (if (> consumption capacity) (- consumption capacity) u0),
      balanced: (is-eq capacity consumption)
    })
  )
)

(define-read-only (is-grid-stable)
  (ok (and
    (not (var-get emergency-mode))
    (<= (calculate-grid-load) (- u100 (var-get reserve-threshold)))
  ))
)

(define-read-only (get-reserve-capacity)
  (let
    (
      (capacity (var-get total-capacity))
      (consumption (var-get total-consumption))
    )
    (ok (if (> capacity consumption) (- capacity consumption) u0))
  )
)

;; title: energy-grid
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

