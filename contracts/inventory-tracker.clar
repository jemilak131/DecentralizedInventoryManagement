;; Inventory Tracker Contract
;; Tracks real-time inventory levels across multiple locations
;; Manages stock movements, product catalog, and location-specific data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-insufficient-stock (err u103))
(define-constant err-location-not-found (err u104))
(define-constant err-product-not-found (err u105))
(define-constant err-already-exists (err u106))

;; Data Variables
(define-data-var contract-admin principal tx-sender)
(define-data-var total-locations uint u0)
(define-data-var total-products uint u0)

;; Data Maps
;; Location registry
(define-map locations
  { location-id: uint }
  {
    name: (string-ascii 50),
    address: (string-ascii 100),
    manager: principal,
    active: bool,
    created-at: uint
  }
)

;; Product catalog
(define-map products
  { product-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    category: (string-ascii 30),
    unit: (string-ascii 20),
    cost-price: uint,
    selling-price: uint,
    active: bool,
    created-at: uint
  }
)

;; Inventory levels by location and product
(define-map inventory
  { location-id: uint, product-id: uint }
  {
    quantity: uint,
    reserved: uint,
    last-updated: uint,
    last-updated-by: principal
  }
)

;; Inventory movement history
(define-map inventory-movements
  { movement-id: uint }
  {
    location-id: uint,
    product-id: uint,
    movement-type: (string-ascii 10), ;; "in" or "out"
    quantity: uint,
    reference: (string-ascii 50),
    reason: (string-ascii 100),
    timestamp: uint,
    processed-by: principal
  }
)

(define-data-var next-movement-id uint u1)

;; Location summary statistics
(define-map location-stats
  { location-id: uint }
  {
    total-products: uint,
    total-value: uint,
    last-activity: uint
  }
)

;; Read-only functions

;; Get location details
(define-read-only (get-location (location-id uint))
  (map-get? locations { location-id: location-id })
)

;; Get product details
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Get inventory level for specific location and product
(define-read-only (get-inventory-level (location-id uint) (product-id uint))
  (map-get? inventory { location-id: location-id, product-id: product-id })
)

;; Get available stock (quantity minus reserved)
(define-read-only (get-available-stock (location-id uint) (product-id uint))
  (match (get-inventory-level location-id product-id)
    inventory-data (ok (- (get quantity inventory-data) (get reserved inventory-data)))
    err-not-found
  )
)

;; Get total inventory value for a location
(define-read-only (get-location-inventory-value (location-id uint))
  (match (map-get? location-stats { location-id: location-id })
    stats (ok (get total-value stats))
    (ok u0)
  )
)

;; Check if location exists
(define-read-only (is-location-active (location-id uint))
  (match (get-location location-id)
    location-data (get active location-data)
    false
  )
)

;; Check if product exists
(define-read-only (is-product-active (product-id uint))
  (match (get-product product-id)
    product-data (get active product-data)
    false
  )
)

;; Get movement history entry
(define-read-only (get-movement (movement-id uint))
  (map-get? inventory-movements { movement-id: movement-id })
)

;; Get total locations count
(define-read-only (get-total-locations)
  (var-get total-locations)
)

;; Get total products count
(define-read-only (get-total-products)
  (var-get total-products)
)

;; Public functions

;; Register a new location
(define-public (register-location (location-id uint) (name (string-ascii 50)) 
                                  (address (string-ascii 100)) (manager principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (is-none (get-location location-id)) err-already-exists)
    
    (map-set locations
      { location-id: location-id }
      {
        name: name,
        address: address,
        manager: manager,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    (map-set location-stats
      { location-id: location-id }
      {
        total-products: u0,
        total-value: u0,
        last-activity: stacks-block-height
      }
    )
    
    (var-set total-locations (+ (var-get total-locations) u1))
    (ok location-id)
  )
)

;; Register a new product
(define-public (register-product (product-id uint) (name (string-ascii 50)) 
                                (description (string-ascii 200)) (category (string-ascii 30))
                                (unit (string-ascii 20)) (cost-price uint) (selling-price uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (is-none (get-product product-id)) err-already-exists)
    
    (map-set products
      { product-id: product-id }
      {
        name: name,
        description: description,
        category: category,
        unit: unit,
        cost-price: cost-price,
        selling-price: selling-price,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    (var-set total-products (+ (var-get total-products) u1))
    (ok product-id)
  )
)

;; Add inventory (stock in)
(define-public (add-inventory (location-id uint) (product-id uint) (quantity uint) 
                             (reference (string-ascii 50)) (reason (string-ascii 100)))
  (begin
    (asserts! (> quantity u0) err-invalid-amount)
    (asserts! (is-location-active location-id) err-location-not-found)
    (asserts! (is-product-active product-id) err-product-not-found)
    
    (let ((current-inventory (default-to 
                              { quantity: u0, reserved: u0, last-updated: u0, last-updated-by: tx-sender }
                              (get-inventory-level location-id product-id)))
          (movement-id (var-get next-movement-id)))
      
      ;; Update inventory level
      (map-set inventory
        { location-id: location-id, product-id: product-id }
        {
          quantity: (+ (get quantity current-inventory) quantity),
          reserved: (get reserved current-inventory),
          last-updated: stacks-block-height,
          last-updated-by: tx-sender
        }
      )
      
      ;; Record movement
      (map-set inventory-movements
        { movement-id: movement-id }
        {
          location-id: location-id,
          product-id: product-id,
          movement-type: "in",
          quantity: quantity,
          reference: reference,
          reason: reason,
          timestamp: stacks-block-height,
          processed-by: tx-sender
        }
      )
      
      ;; Update location stats
      (update-location-stats location-id product-id)
      
      ;; Increment movement ID
      (var-set next-movement-id (+ movement-id u1))
      (ok movement-id)
    )
  )
)

;; Remove inventory (stock out)
(define-public (remove-inventory (location-id uint) (product-id uint) (quantity uint)
                                (reference (string-ascii 50)) (reason (string-ascii 100)))
  (begin
    (asserts! (> quantity u0) err-invalid-amount)
    (asserts! (is-location-active location-id) err-location-not-found)
    (asserts! (is-product-active product-id) err-product-not-found)
    
    (let ((current-inventory (unwrap! (get-inventory-level location-id product-id) err-not-found))
          (available-stock (- (get quantity current-inventory) (get reserved current-inventory)))
          (movement-id (var-get next-movement-id)))
      
      (asserts! (>= available-stock quantity) err-insufficient-stock)
      
      ;; Update inventory level
      (map-set inventory
        { location-id: location-id, product-id: product-id }
        {
          quantity: (- (get quantity current-inventory) quantity),
          reserved: (get reserved current-inventory),
          last-updated: stacks-block-height,
          last-updated-by: tx-sender
        }
      )
      
      ;; Record movement
      (map-set inventory-movements
        { movement-id: movement-id }
        {
          location-id: location-id,
          product-id: product-id,
          movement-type: "out",
          quantity: quantity,
          reference: reference,
          reason: reason,
          timestamp: stacks-block-height,
          processed-by: tx-sender
        }
      )
      
      ;; Update location stats
      (update-location-stats location-id product-id)
      
      ;; Increment movement ID
      (var-set next-movement-id (+ movement-id u1))
      (ok movement-id)
    )
  )
)

;; Reserve inventory
(define-public (reserve-inventory (location-id uint) (product-id uint) (quantity uint))
  (begin
    (asserts! (> quantity u0) err-invalid-amount)
    (asserts! (is-location-active location-id) err-location-not-found)
    (asserts! (is-product-active product-id) err-product-not-found)
    
    (let ((current-inventory (unwrap! (get-inventory-level location-id product-id) err-not-found))
          (available-stock (- (get quantity current-inventory) (get reserved current-inventory))))
      
      (asserts! (>= available-stock quantity) err-insufficient-stock)
      
      (map-set inventory
        { location-id: location-id, product-id: product-id }
        {
          quantity: (get quantity current-inventory),
          reserved: (+ (get reserved current-inventory) quantity),
          last-updated: stacks-block-height,
          last-updated-by: tx-sender
        }
      )
      
      (ok true)
    )
  )
)

;; Release reserved inventory
(define-public (release-reservation (location-id uint) (product-id uint) (quantity uint))
  (begin
    (asserts! (> quantity u0) err-invalid-amount)
    (asserts! (is-location-active location-id) err-location-not-found)
    (asserts! (is-product-active product-id) err-product-not-found)
    
    (let ((current-inventory (unwrap! (get-inventory-level location-id product-id) err-not-found)))
      
      (asserts! (>= (get reserved current-inventory) quantity) err-insufficient-stock)
      
      (map-set inventory
        { location-id: location-id, product-id: product-id }
        {
          quantity: (get quantity current-inventory),
          reserved: (- (get reserved current-inventory) quantity),
          last-updated: stacks-block-height,
          last-updated-by: tx-sender
        }
      )
      
      (ok true)
    )
  )
)

;; Private helper functions

;; Update location statistics
(define-private (update-location-stats (location-id uint) (product-id uint))
  (let ((current-stats (default-to 
                        { total-products: u0, total-value: u0, last-activity: u0 }
                        (map-get? location-stats { location-id: location-id })))
        (product-data (unwrap-panic (get-product product-id)))
        (inventory-data (unwrap-panic (get-inventory-level location-id product-id))))
    
    (map-set location-stats
      { location-id: location-id }
      {
        total-products: (get total-products current-stats),
        total-value: (* (get quantity inventory-data) (get cost-price product-data)),
        last-activity: stacks-block-height
      }
    )
  )
)

;; Admin functions

;; Update contract admin
(define-public (update-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Deactivate location
(define-public (deactivate-location (location-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((location-data (unwrap! (get-location location-id) err-not-found)))
      (map-set locations
        { location-id: location-id }
        (merge location-data { active: false })
      )
      (ok true)
    )
  )
)

;; Deactivate product
(define-public (deactivate-product (product-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((product-data (unwrap! (get-product product-id) err-not-found)))
      (map-set products
        { product-id: product-id }
        (merge product-data { active: false })
      )
      (ok true)
    )
  )
)

