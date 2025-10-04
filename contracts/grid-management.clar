;; Grid Management Contract
;; Coordinates grid stability and load balancing through incentive mechanisms,
;; monitors energy production and consumption patterns, handles emergency grid responses
;; and blackout prevention, and manages community energy storage systems with fair access protocols.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-EXISTS (err u202))
(define-constant ERR-INSUFFICIENT-CAPACITY (err u203))
(define-constant ERR-INVALID-AMOUNT (err u204))
(define-constant ERR-INVALID-STATUS (err u205))
(define-constant ERR-EMERGENCY-ACTIVE (err u206))
(define-constant ERR-CAPACITY-EXCEEDED (err u207))
(define-constant GRID-STABILITY-THRESHOLD u80)
(define-constant EMERGENCY-THRESHOLD u60)
(define-constant MAX-STORAGE-CAPACITY u5000)
(define-constant LOAD-BALANCING-REWARD u25)
(define-constant EMERGENCY-RESPONSE-REWARD u50)
(define-constant PEAK-DEMAND-MULTIPLIER u150)
(define-constant OFF-PEAK-MULTIPLIER u75)

;; Data Variables
(define-data-var current-grid-load uint u0)
(define-data-var grid-capacity uint u10000)
(define-data-var grid-stability-score uint u100)
(define-data-var emergency-mode-active bool false)
(define-data-var total-storage-available uint u0)
(define-data-var peak-demand-hours (list 4 uint) (list u17 u18 u19 u20))
(define-data-var next-storage-id uint u1)
(define-data-var next-response-id uint u1)
(define-data-var demand-response-active bool false)

;; Data Maps
(define-map grid-nodes
  { node-id: (string-ascii 32) }
  {
    operator: principal,
    location: (string-ascii 50),
    capacity: uint,
    current-load: uint,
    status: (string-ascii 20),
    last-updated: uint,
    incentive-earned: uint
  }
)

(define-map load-balancing-participants
  { participant: principal }
  {
    node-id: (string-ascii 32),
    capacity-provided: uint,
    load-reduced: uint,
    rewards-earned: uint,
    participation-score: uint,
    last-participation: uint
  }
)

(define-map energy-storage-systems
  { storage-id: uint }
  {
    owner: principal,
    location: (string-ascii 50),
    total-capacity: uint,
    available-capacity: uint,
    charge-rate: uint,
    discharge-rate: uint,
    status: (string-ascii 20),
    access-price: uint
  }
)

(define-map storage-allocations
  { allocation-id: uint }
  {
    user: principal,
    storage-id: uint,
    allocated-capacity: uint,
    allocation-start: uint,
    allocation-end: uint,
    total-cost: uint,
    status: (string-ascii 20)
  }
)

(define-map emergency-responses
  { response-id: uint }
  {
    responder: principal,
    response-type: (string-ascii 20),
    capacity-provided: uint,
    response-time: uint,
    effectiveness-score: uint,
    reward-amount: uint,
    status: (string-ascii 20)
  }
)

(define-map demand-response-programs
  { program-id: uint }
  {
    coordinator: principal,
    target-reduction: uint,
    incentive-rate: uint,
    start-time: uint,
    end-time: uint,
    participants: uint,
    total-reduction-achieved: uint,
    status: (string-ascii 20)
  }
)

(define-map grid-monitoring-data
  { timestamp: uint }
  {
    total-production: uint,
    total-consumption: uint,
    renewable-percentage: uint,
    grid-frequency: uint,
    voltage-stability: uint,
    transmission-losses: uint
  }
)

;; Public Functions

;; Register a grid node
(define-public (register-grid-node
  (node-id (string-ascii 32))
  (location (string-ascii 50))
  (capacity uint)
)
  (let
    (
      (existing-node (map-get? grid-nodes { node-id: node-id }))
    )
    (asserts! (is-none existing-node) ERR-ALREADY-EXISTS)
    (asserts! (> capacity u0) ERR-INVALID-AMOUNT)
    
    (map-set grid-nodes
      { node-id: node-id }
      {
        operator: tx-sender,
        location: location,
        capacity: capacity,
        current-load: u0,
        status: "active",
        last-updated: stacks-block-height,
        incentive-earned: u0
      }
    )
    
    ;; Update grid capacity
    (var-set grid-capacity (+ (var-get grid-capacity) capacity))
    (ok node-id)
  )
)

;; Update grid node status
(define-public (update-grid-node-load
  (node-id (string-ascii 32))
  (current-load uint)
)
  (let
    (
      (node (unwrap! (map-get? grid-nodes { node-id: node-id }) ERR-NOT-FOUND))
    )
    (asserts! (is-eq (get operator node) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (<= current-load (get capacity node)) ERR-CAPACITY-EXCEEDED)
    
    (map-set grid-nodes
      { node-id: node-id }
      (merge node {
        current-load: current-load,
        last-updated: stacks-block-height
      })
    )
    
    ;; Update total grid load
    (var-set current-grid-load 
      (+ (- (var-get current-grid-load) (get current-load node)) current-load))
    
    ;; Calculate and update grid stability
    (unwrap-panic (calculate-grid-stability))
    (ok true)
  )
)

;; Participate in load balancing
(define-public (participate-in-load-balancing
  (node-id (string-ascii 32))
  (capacity-to-provide uint)
  (load-to-reduce uint)
)
  (let
    (
      (node (unwrap! (map-get? grid-nodes { node-id: node-id }) ERR-NOT-FOUND))
      (participant (default-to {
        node-id: "",
        capacity-provided: u0,
        load-reduced: u0,
        rewards-earned: u0,
        participation-score: u0,
        last-participation: u0
      } (map-get? load-balancing-participants { participant: tx-sender })))
      (reward-amount (* (+ capacity-to-provide load-to-reduce) LOAD-BALANCING-REWARD))
    )
    (asserts! (is-eq (get operator node) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (<= capacity-to-provide (get capacity node)) ERR-INSUFFICIENT-CAPACITY)
    
    (map-set load-balancing-participants
      { participant: tx-sender }
      {
        node-id: node-id,
        capacity-provided: (+ (get capacity-provided participant) capacity-to-provide),
        load-reduced: (+ (get load-reduced participant) load-to-reduce),
        rewards-earned: (+ (get rewards-earned participant) reward-amount),
        participation-score: (+ (get participation-score participant) u10),
        last-participation: stacks-block-height
      }
    )
    
    ;; Award incentive to node
    (map-set grid-nodes
      { node-id: node-id }
      (merge node {
        incentive-earned: (+ (get incentive-earned node) reward-amount)
      })
    )
    
    (ok reward-amount)
  )
)

;; Register energy storage system
(define-public (register-energy-storage
  (location (string-ascii 50))
  (total-capacity uint)
  (charge-rate uint)
  (discharge-rate uint)
  (access-price uint)
)
  (let
    (
      (storage-id (var-get next-storage-id))
    )
    (asserts! (> total-capacity u0) ERR-INVALID-AMOUNT)
    (asserts! (> charge-rate u0) ERR-INVALID-AMOUNT)
    (asserts! (> discharge-rate u0) ERR-INVALID-AMOUNT)
    
    (map-set energy-storage-systems
      { storage-id: storage-id }
      {
        owner: tx-sender,
        location: location,
        total-capacity: total-capacity,
        available-capacity: total-capacity,
        charge-rate: charge-rate,
        discharge-rate: discharge-rate,
        status: "available",
        access-price: access-price
      }
    )
    
    (var-set next-storage-id (+ storage-id u1))
    (var-set total-storage-available (+ (var-get total-storage-available) total-capacity))
    (ok storage-id)
  )
)

;; Allocate storage capacity
(define-public (allocate-storage-capacity
  (storage-id uint)
  (capacity-needed uint)
  (duration-blocks uint)
)
  (let
    (
      (storage (unwrap! (map-get? energy-storage-systems { storage-id: storage-id }) ERR-NOT-FOUND))
      (allocation-id (+ (var-get next-storage-id) u1000))
      (total-cost (* capacity-needed (get access-price storage) duration-blocks))
    )
    (asserts! (<= capacity-needed (get available-capacity storage)) ERR-INSUFFICIENT-CAPACITY)
    (asserts! (> duration-blocks u0) ERR-INVALID-AMOUNT)
    
    ;; Create allocation
    (map-set storage-allocations
      { allocation-id: allocation-id }
      {
        user: tx-sender,
        storage-id: storage-id,
        allocated-capacity: capacity-needed,
        allocation-start: stacks-block-height,
        allocation-end: (+ stacks-block-height duration-blocks),
        total-cost: total-cost,
        status: "active"
      }
    )
    
    ;; Update storage availability
    (map-set energy-storage-systems
      { storage-id: storage-id }
      (merge storage {
        available-capacity: (- (get available-capacity storage) capacity-needed)
      })
    )
    
    (ok allocation-id)
  )
)

;; Respond to grid emergency
(define-public (respond-to-emergency
  (response-type (string-ascii 20))
  (capacity-provided uint)
)
  (let
    (
      (response-id (var-get next-response-id))
      (response-time (if (var-get emergency-mode-active) u1 u999))
      (effectiveness-score (if (<= response-time u5) u100 u50))
      (reward (if (> effectiveness-score u75) 
                  (* capacity-provided EMERGENCY-RESPONSE-REWARD)
                  (* capacity-provided (/ EMERGENCY-RESPONSE-REWARD u2))))
    )
    (asserts! (var-get emergency-mode-active) ERR-UNAUTHORIZED)
    (asserts! (> capacity-provided u0) ERR-INVALID-AMOUNT)
    
    (map-set emergency-responses
      { response-id: response-id }
      {
        responder: tx-sender,
        response-type: response-type,
        capacity-provided: capacity-provided,
        response-time: response-time,
        effectiveness-score: effectiveness-score,
        reward-amount: reward,
        status: "completed"
      }
    )
    
    (var-set next-response-id (+ response-id u1))
    (ok reward)
  )
)

;; Create demand response program
(define-public (create-demand-response-program
  (target-reduction uint)
  (incentive-rate uint)
  (duration-blocks uint)
)
  (let
    (
      (program-id (+ (var-get next-response-id) u2000))
    )
    (asserts! (> target-reduction u0) ERR-INVALID-AMOUNT)
    (asserts! (> incentive-rate u0) ERR-INVALID-AMOUNT)
    (asserts! (> duration-blocks u0) ERR-INVALID-AMOUNT)
    
    (map-set demand-response-programs
      { program-id: program-id }
      {
        coordinator: tx-sender,
        target-reduction: target-reduction,
        incentive-rate: incentive-rate,
        start-time: stacks-block-height,
        end-time: (+ stacks-block-height duration-blocks),
        participants: u0,
        total-reduction-achieved: u0,
        status: "active"
      }
    )
    
    (var-set demand-response-active true)
    (ok program-id)
  )
)

;; Record grid monitoring data
(define-public (record-monitoring-data
  (total-production uint)
  (total-consumption uint)
  (renewable-percentage uint)
  (grid-frequency uint)
  (voltage-stability uint)
)
  (let
    (
      (transmission-losses (if (> total-production total-consumption)
                              (- total-production total-consumption)
                              u0))
    )
    (map-set grid-monitoring-data
      { timestamp: stacks-block-height }
      {
        total-production: total-production,
        total-consumption: total-consumption,
        renewable-percentage: renewable-percentage,
        grid-frequency: grid-frequency,
        voltage-stability: voltage-stability,
        transmission-losses: transmission-losses
      }
    )
    
    ;; Update emergency mode based on voltage stability
    (if (< voltage-stability EMERGENCY-THRESHOLD)
        (var-set emergency-mode-active true)
        (if (and (var-get emergency-mode-active) (> voltage-stability GRID-STABILITY-THRESHOLD))
            (var-set emergency-mode-active false)
            true
        )
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get grid node details
(define-read-only (get-grid-node (node-id (string-ascii 32)))
  (map-get? grid-nodes { node-id: node-id })
)

;; Get load balancing participant info
(define-read-only (get-load-balancing-participant (participant principal))
  (map-get? load-balancing-participants { participant: participant })
)

;; Get energy storage system details
(define-read-only (get-energy-storage-system (storage-id uint))
  (map-get? energy-storage-systems { storage-id: storage-id })
)

;; Get storage allocation details
(define-read-only (get-storage-allocation (allocation-id uint))
  (map-get? storage-allocations { allocation-id: allocation-id })
)

;; Get emergency response details
(define-read-only (get-emergency-response (response-id uint))
  (map-get? emergency-responses { response-id: response-id })
)

;; Get demand response program details
(define-read-only (get-demand-response-program (program-id uint))
  (map-get? demand-response-programs { program-id: program-id })
)

;; Get grid monitoring data
(define-read-only (get-monitoring-data (timestamp uint))
  (map-get? grid-monitoring-data { timestamp: timestamp })
)

;; Get grid status overview
(define-read-only (get-grid-status)
  {
    current-grid-load: (var-get current-grid-load),
    grid-capacity: (var-get grid-capacity),
    grid-stability-score: (var-get grid-stability-score),
    emergency-mode-active: (var-get emergency-mode-active),
    total-storage-available: (var-get total-storage-available),
    demand-response-active: (var-get demand-response-active),
    load-percentage: (if (> (var-get grid-capacity) u0)
                        (/ (* (var-get current-grid-load) u100) (var-get grid-capacity))
                        u0)
  }
)

;; Check if it's peak demand hours
(define-read-only (is-peak-demand-time)
  (let
    (
      (current-hour (mod stacks-block-height u24))
      (peak-hours (var-get peak-demand-hours))
    )
    (is-some (index-of peak-hours current-hour))
  )
)

;; Calculate load balancing incentive
(define-read-only (calculate-load-incentive (capacity uint))
  (let
    (
      (base-incentive (* capacity LOAD-BALANCING-REWARD))
      (peak-multiplier (if (is-peak-demand-time) PEAK-DEMAND-MULTIPLIER OFF-PEAK-MULTIPLIER))
    )
    (/ (* base-incentive peak-multiplier) u100)
  )
)

;; Private Functions

;; Calculate grid stability score
(define-private (calculate-grid-stability)
  (let
    (
      (load-percentage (if (> (var-get grid-capacity) u0)
                          (/ (* (var-get current-grid-load) u100) (var-get grid-capacity))
                          u0))
      (stability-score (if (<= load-percentage u80) u100
                          (if (<= load-percentage u90) u75
                              (if (<= load-percentage u95) u50 u25))))
    )
    (var-set grid-stability-score stability-score)
    
    ;; Update emergency mode based on stability
    (if (< stability-score EMERGENCY-THRESHOLD)
        (var-set emergency-mode-active true)
        (if (and (var-get emergency-mode-active) (> stability-score GRID-STABILITY-THRESHOLD))
            (var-set emergency-mode-active false)
            true
        )
    )
    (ok stability-score)
  )
)

