;; Local Energy Cooperative - Production Tracking Contract
;; Track energy production from various community sources and monitor consumption patterns

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-data (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-inactive-source (err u205))
(define-constant err-invalid-reading (err u206))

;; Data Variables
(define-data-var next-source-id uint u1)
(define-data-var next-reading-id uint u1)
(define-data-var next-consumer-id uint u1)
(define-data-var reporting-interval uint u144) ;; ~24 hours in blocks
(define-data-var efficiency-threshold uint u85) ;; 85% efficiency threshold

;; Data Maps
(define-map energy-sources
  { source-id: uint }
  {
    owner: principal,
    source-name: (string-ascii 50),
    source-type: (string-ascii 30), ;; "solar", "wind", "hydro", "battery", "grid"
    location: (string-ascii 100),
    capacity-kw: uint, ;; Capacity in kilowatts
    installation-date: uint,
    last-maintenance: uint,
    active: bool,
    certified: bool,
    total-production: uint, ;; Total kWh produced
    total-readings: uint
  }
)

(define-map production-readings
  { reading-id: uint }
  {
    source-id: uint,
    timestamp: uint,
    production-kwh: uint, ;; Energy produced in kWh for this period
    efficiency-percent: uint, ;; Efficiency percentage (0-100)
    weather-conditions: (optional (string-ascii 50)),
    maintenance-needed: bool,
    recorded-by: principal,
    validated: bool,
    validator: (optional principal)
  }
)

(define-map energy-consumers
  { consumer-id: uint }
  {
    principal: principal,
    consumer-name: (string-ascii 50),
    consumer-type: (string-ascii 20), ;; "residential", "commercial", "industrial"
    location: (string-ascii 100),
    meter-id: (string-ascii 30),
    connection-date: uint,
    active: bool,
    total-consumption: uint,
    current-month-usage: uint
  }
)

(define-map consumption-readings
  { reading-id: uint }
  {
    consumer-id: uint,
    timestamp: uint,
    consumption-kwh: uint, ;; Energy consumed in kWh for this period
    peak-demand-kw: uint, ;; Peak demand during this period
    time-of-use: (string-ascii 20), ;; "peak", "off-peak", "shoulder"
    recorded-by: principal,
    meter-reading: uint,
    billing-period: uint
  }
)

(define-map daily-summaries
  { date: uint }
  {
    total-production: uint,
    total-consumption: uint,
    peak-demand: uint,
    renewable-percentage: uint,
    grid-import: uint,
    grid-export: uint,
    active-sources: uint,
    active-consumers: uint
  }
)

(define-map source-performance
  { source-id: uint, period: uint }
  {
    average-efficiency: uint,
    total-production: uint,
    uptime-percentage: uint,
    maintenance-events: uint,
    performance-score: uint ;; Overall performance score 0-100
  }
)

(define-map consumer-by-principal
  { principal: principal }
  { consumer-id: uint }
)

;; Public Functions

;; Register new energy source
(define-public (register-energy-source (source-name (string-ascii 50)) (source-type (string-ascii 30)) (location (string-ascii 100)) (capacity-kw uint))
  (let
    (
      (source-id (var-get next-source-id))
      (current-time u1000000)
    )
    (asserts! (> capacity-kw u0) err-invalid-data)
    (asserts! (or (is-eq source-type "solar") 
                  (or (is-eq source-type "wind") 
                      (or (is-eq source-type "hydro") 
                          (or (is-eq source-type "battery") 
                              (is-eq source-type "grid"))))) err-invalid-data)
    
    ;; Create energy source record
    (map-set energy-sources
      {source-id: source-id}
      {
        owner: tx-sender,
        source-name: source-name,
        source-type: source-type,
        location: location,
        capacity-kw: capacity-kw,
        installation-date: current-time,
        last-maintenance: current-time,
        active: true,
        certified: false, ;; Requires certification process
        total-production: u0,
        total-readings: u0
      }
    )
    
    ;; Increment source ID
    (var-set next-source-id (+ source-id u1))
    
    (ok source-id)
  )
)

;; Log production reading
(define-public (log-production-reading (source-id uint) (production-kwh uint) (efficiency-percent uint) (weather-conditions (optional (string-ascii 50))) (maintenance-needed bool))
  (let
    (
      (reading-id (var-get next-reading-id))
      (current-time u1000000)
      (source (unwrap! (map-get? energy-sources {source-id: source-id}) err-not-found))
    )
    (asserts! (get active source) err-inactive-source)
    (asserts! (is-eq tx-sender (get owner source)) err-unauthorized)
    (asserts! (<= efficiency-percent u100) err-invalid-reading)
    
    ;; Create production reading
    (map-set production-readings
      {reading-id: reading-id}
      {
        source-id: source-id,
        timestamp: current-time,
        production-kwh: production-kwh,
        efficiency-percent: efficiency-percent,
        weather-conditions: weather-conditions,
        maintenance-needed: maintenance-needed,
        recorded-by: tx-sender,
        validated: false,
        validator: none
      }
    )
    
    ;; Update source totals
    (map-set energy-sources
      {source-id: source-id}
      (merge source {
        total-production: (+ (get total-production source) production-kwh),
        total-readings: (+ (get total-readings source) u1)
      })
    )
    
    ;; Update daily summary
    (unwrap-panic (update-daily-summary current-time production-kwh u0))
    
    ;; Increment reading ID
    (var-set next-reading-id (+ reading-id u1))
    
    (ok reading-id)
  )
)

;; Register energy consumer
(define-public (register-energy-consumer (consumer-name (string-ascii 50)) (consumer-type (string-ascii 20)) (location (string-ascii 100)) (meter-id (string-ascii 30)))
  (let
    (
      (consumer-id (var-get next-consumer-id))
      (current-time u1000000)
    )
    (asserts! (is-none (map-get? consumer-by-principal {principal: tx-sender})) err-already-exists)
    (asserts! (or (is-eq consumer-type "residential") 
                  (or (is-eq consumer-type "commercial") 
                      (is-eq consumer-type "industrial"))) err-invalid-data)
    
    ;; Create consumer record
    (map-set energy-consumers
      {consumer-id: consumer-id}
      {
        principal: tx-sender,
        consumer-name: consumer-name,
        consumer-type: consumer-type,
        location: location,
        meter-id: meter-id,
        connection-date: current-time,
        active: true,
        total-consumption: u0,
        current-month-usage: u0
      }
    )
    
    ;; Map principal to consumer ID
    (map-set consumer-by-principal
      {principal: tx-sender}
      {consumer-id: consumer-id}
    )
    
    ;; Increment consumer ID
    (var-set next-consumer-id (+ consumer-id u1))
    
    (ok consumer-id)
  )
)

;; Log consumption reading
(define-public (log-consumption-reading (consumer-id uint) (consumption-kwh uint) (peak-demand-kw uint) (time-of-use (string-ascii 20)) (meter-reading uint))
  (let
    (
      (reading-id (var-get next-reading-id))
      (current-time u1000000)
      (consumer (unwrap! (map-get? energy-consumers {consumer-id: consumer-id}) err-not-found))
    )
    (asserts! (get active consumer) err-inactive-source)
    (asserts! (is-eq tx-sender (get principal consumer)) err-unauthorized)
    (asserts! (or (is-eq time-of-use "peak") 
                  (or (is-eq time-of-use "off-peak") 
                      (is-eq time-of-use "shoulder"))) err-invalid-data)
    
    ;; Create consumption reading
    (map-set consumption-readings
      {reading-id: reading-id}
      {
        consumer-id: consumer-id,
        timestamp: current-time,
        consumption-kwh: consumption-kwh,
        peak-demand-kw: peak-demand-kw,
        time-of-use: time-of-use,
        recorded-by: tx-sender,
        meter-reading: meter-reading,
        billing-period: (/ current-time u43200) ;; Approximate monthly periods
      }
    )
    
    ;; Update consumer totals
    (map-set energy-consumers
      {consumer-id: consumer-id}
      (merge consumer {
        total-consumption: (+ (get total-consumption consumer) consumption-kwh),
        current-month-usage: (+ (get current-month-usage consumer) consumption-kwh)
      })
    )
    
    ;; Update daily summary
    (unwrap-panic (update-daily-summary current-time u0 consumption-kwh))
    
    ;; Increment reading ID
    (var-set next-reading-id (+ reading-id u1))
    
    (ok reading-id)
  )
)

;; Validate production reading (for certified validators)
(define-public (validate-production-reading (reading-id uint) (approved bool))
  (let
    (
      (reading (unwrap! (map-get? production-readings {reading-id: reading-id}) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only) ;; Only contract owner can validate for now
    (asserts! (not (get validated reading)) err-invalid-data)
    
    ;; Update reading validation status
    (map-set production-readings
      {reading-id: reading-id}
      (merge reading {
        validated: approved,
        validator: (some tx-sender)
      })
    )
    
    (ok approved)
  )
)

;; Calculate source efficiency over period
(define-public (calculate-source-efficiency (source-id uint) (period-blocks uint))
  (let
    (
      (source (unwrap! (map-get? energy-sources {source-id: source-id}) err-not-found))
      (current-time u1000000)
      (period-start (- current-time period-blocks))
      ;; Simplified calculation - in practice would aggregate readings over period
      (avg-efficiency u75) ;; Placeholder
      (performance-score (if (>= avg-efficiency (var-get efficiency-threshold)) u90 u60))
    )
    (asserts! (get active source) err-inactive-source)
    
    ;; Update source performance record
    (map-set source-performance
      {source-id: source-id, period: (/ current-time period-blocks)}
      {
        average-efficiency: avg-efficiency,
        total-production: (get total-production source),
        uptime-percentage: u95, ;; Placeholder
        maintenance-events: u2, ;; Placeholder
        performance-score: performance-score
      }
    )
    
    (ok performance-score)
  )
)

;; Schedule maintenance for energy source
(define-public (schedule-maintenance (source-id uint))
  (let
    (
      (source (unwrap! (map-get? energy-sources {source-id: source-id}) err-not-found))
      (current-time u1000000)
    )
    (asserts! (is-eq tx-sender (get owner source)) err-unauthorized)
    (asserts! (get active source) err-inactive-source)
    
    ;; Update last maintenance date
    (map-set energy-sources
      {source-id: source-id}
      (merge source {last-maintenance: current-time})
    )
    
    (ok true)
  )
)

;; Private Helper Functions

(define-private (update-daily-summary (timestamp uint) (production-kwh uint) (consumption-kwh uint))
  (let
    (
      (date (/ timestamp u144)) ;; Approximate daily periods
      (existing-summary (default-to 
        {total-production: u0, total-consumption: u0, peak-demand: u0, 
         renewable-percentage: u0, grid-import: u0, grid-export: u0, 
         active-sources: u0, active-consumers: u0} 
        (map-get? daily-summaries {date: date})))
    )
    (map-set daily-summaries
      {date: date}
      {
        total-production: (+ (get total-production existing-summary) production-kwh),
        total-consumption: (+ (get total-consumption existing-summary) consumption-kwh),
        peak-demand: (get peak-demand existing-summary), ;; Would need more complex logic
        renewable-percentage: u80, ;; Placeholder calculation
        grid-import: (get grid-import existing-summary),
        grid-export: (get grid-export existing-summary),
        active-sources: (- (var-get next-source-id) u1),
        active-consumers: (- (var-get next-consumer-id) u1)
      }
    )
    (ok true)
  )
)

(define-private (calculate-renewable-percentage (total-production uint) (renewable-production uint))
  (if (> total-production u0)
    (/ (* renewable-production u100) total-production)
    u0
  )
)

;; Read-only Functions

(define-read-only (get-energy-source (source-id uint))
  (map-get? energy-sources {source-id: source-id})
)

(define-read-only (get-production-reading (reading-id uint))
  (map-get? production-readings {reading-id: reading-id})
)

(define-read-only (get-energy-consumer (consumer-id uint))
  (map-get? energy-consumers {consumer-id: consumer-id})
)

(define-read-only (get-consumption-reading (reading-id uint))
  (map-get? consumption-readings {reading-id: reading-id})
)

(define-read-only (get-daily-summary (date uint))
  (map-get? daily-summaries {date: date})
)

(define-read-only (get-source-performance (source-id uint) (period uint))
  (map-get? source-performance {source-id: source-id, period: period})
)

(define-read-only (get-consumer-by-principal (consumer-principal principal))
  (match (map-get? consumer-by-principal {principal: consumer-principal})
    consumer-ref (map-get? energy-consumers {consumer-id: (get consumer-id consumer-ref)})
    none
  )
)

(define-read-only (get-cooperative-stats)
  {
    total-sources: (- (var-get next-source-id) u1),
    total-consumers: (- (var-get next-consumer-id) u1),
    total-readings: (- (var-get next-reading-id) u1),
    reporting-interval: (var-get reporting-interval),
    efficiency-threshold: (var-get efficiency-threshold)
  }
)

(define-read-only (get-energy-balance (date uint))
  (match (map-get? daily-summaries {date: date})
    summary
      (some {
        date: date,
        production: (get total-production summary),
        consumption: (get total-consumption summary),
        balance: (if (> (get total-production summary) (get total-consumption summary))
          (- (get total-production summary) (get total-consumption summary))
          u0),
        deficit: (if (> (get total-consumption summary) (get total-production summary))
          (- (get total-consumption summary) (get total-production summary))
          u0),
        self-sufficiency: (if (> (get total-consumption summary) u0)
          (/ (* (get total-production summary) u100) (get total-consumption summary))
          u0)
      })
    none
  )
)

(define-read-only (is-source-efficient (source-id uint))
  (match (map-get? energy-sources {source-id: source-id})
    source
      (let
        (
          (recent-performance (map-get? source-performance {source-id: source-id, period: u1}))
        )
        (match recent-performance
          perf (>= (get average-efficiency perf) (var-get efficiency-threshold))
          true ;; Default to true if no performance data
        )
      )
    false
  )
)

;; title: production-tracking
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

