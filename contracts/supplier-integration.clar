;; Supplier Integration Contract
;; Manages supplier relationships, delivery confirmations, and payment processing
;; Handles supplier performance metrics and invoice management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-amount (err u302))
(define-constant err-already-exists (err u303))
(define-constant err-supplier-inactive (err u304))
(define-constant err-delivery-not-pending (err u305))
(define-constant err-invoice-already-paid (err u306))
(define-constant err-unauthorized (err u307))
(define-constant err-invalid-status (err u308))

;; Data Variables
(define-data-var contract-admin principal tx-sender)
(define-data-var total-suppliers uint u0)
(define-data-var next-delivery-id uint u1)
(define-data-var next-invoice-id uint u1)
(define-data-var next-rating-id uint u1)

;; Data Maps
;; Supplier registry and information
(define-map suppliers
  { supplier-id: uint }
  {
    name: (string-ascii 100),
    contact-person: (string-ascii 50),
    email: (string-ascii 100),
    phone: (string-ascii 20),
    address: (string-ascii 200),
    tax-id: (string-ascii 50),
    payment-terms: uint, ;; days
    active: bool,
    verified: bool,
    registration-date: uint,
    last-updated: uint
  }
)

;; Supplier capabilities and products they can supply
(define-map supplier-capabilities
  { supplier-id: uint, product-category: (string-ascii 30) }
  {
    can-supply: bool,
    lead-time-days: uint,
    minimum-order-quantity: uint,
    price-per-unit: uint,
    currency: (string-ascii 10),
    last-updated: uint
  }
)

;; Delivery tracking and confirmations
(define-map deliveries
  { delivery-id: uint }
  {
    supplier-id: uint,
    purchase-order-id: uint,
    location-id: uint,
    product-id: uint,
    quantity-ordered: uint,
    quantity-delivered: uint,
    delivery-date: uint,
    expected-date: uint,
    status: (string-ascii 20), ;; pending, in-transit, delivered, partial, cancelled
    tracking-number: (string-ascii 50),
    delivery-notes: (string-ascii 200),
    received-by: (optional principal),
    confirmed-at: uint
  }
)

;; Invoice management
(define-map invoices
  { invoice-id: uint }
  {
    supplier-id: uint,
    delivery-id: uint,
    invoice-number: (string-ascii 50),
    amount: uint,
    currency: (string-ascii 10),
    issue-date: uint,
    due-date: uint,
    status: (string-ascii 20), ;; pending, approved, paid, disputed, cancelled
    payment-date: uint,
    approved-by: (optional principal),
    paid-by: (optional principal)
  }
)

;; Supplier ratings and reviews
(define-map supplier-ratings
  { rating-id: uint }
  {
    supplier-id: uint,
    delivery-id: uint,
    quality-rating: uint, ;; 1-5 scale
    timeliness-rating: uint, ;; 1-5 scale
    communication-rating: uint, ;; 1-5 scale
    overall-rating: uint, ;; 1-5 scale
    comments: (string-ascii 500),
    rated-by: principal,
    rating-date: uint
  }
)

;; Supplier aggregate performance metrics
(define-map supplier-metrics
  { supplier-id: uint }
  {
    total-deliveries: uint,
    on-time-deliveries: uint,
    late-deliveries: uint,
    cancelled-deliveries: uint,
    total-invoice-amount: uint,
    average-quality-rating: uint,
    average-timeliness-rating: uint,
    average-communication-rating: uint,
    average-overall-rating: uint,
    total-ratings: uint,
    last-delivery-date: uint,
    last-updated: uint
  }
)

;; Communication logs between system and suppliers
(define-map communication-log
  { log-id: uint }
  {
    supplier-id: uint,
    message-type: (string-ascii 20), ;; order, delivery, payment, general
    subject: (string-ascii 100),
    message: (string-ascii 500),
    sent-by: principal,
    sent-at: uint,
    response: (optional (string-ascii 500)),
    responded-at: uint
  }
)

(define-data-var next-log-id uint u1)

;; Read-only functions

;; Get supplier information
(define-read-only (get-supplier (supplier-id uint))
  (map-get? suppliers { supplier-id: supplier-id })
)

;; Get supplier capabilities for specific product category
(define-read-only (get-supplier-capability (supplier-id uint) (product-category (string-ascii 30)))
  (map-get? supplier-capabilities { supplier-id: supplier-id, product-category: product-category })
)

;; Get delivery information
(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries { delivery-id: delivery-id })
)

;; Get invoice information
(define-read-only (get-invoice (invoice-id uint))
  (map-get? invoices { invoice-id: invoice-id })
)

;; Get supplier rating
(define-read-only (get-supplier-rating (rating-id uint))
  (map-get? supplier-ratings { rating-id: rating-id })
)

;; Get supplier performance metrics
(define-read-only (get-supplier-metrics (supplier-id uint))
  (map-get? supplier-metrics { supplier-id: supplier-id })
)

;; Check if supplier is active and verified
(define-read-only (is-supplier-active (supplier-id uint))
  (match (get-supplier supplier-id)
    supplier-data (and (get active supplier-data) (get verified supplier-data))
    false
  )
)

;; Get communication log entry
(define-read-only (get-communication-log (log-id uint))
  (map-get? communication-log { log-id: log-id })
)

;; Get total suppliers count
(define-read-only (get-total-suppliers)
  (var-get total-suppliers)
)

;; Calculate supplier performance score
(define-read-only (calculate-performance-score (supplier-id uint))
  (match (get-supplier-metrics supplier-id)
    metrics-data
    (let ((on-time-rate (if (> (get total-deliveries metrics-data) u0)
                           (* (/ (get on-time-deliveries metrics-data) 
                                 (get total-deliveries metrics-data)) u100)
                           u0))
          (avg-rating (get average-overall-rating metrics-data)))
      (ok (+ (/ on-time-rate u2) (/ (* avg-rating u20) u2))))
    (ok u0)
  )
)

;; Public functions

;; Register a new supplier
(define-public (register-supplier (supplier-id uint) (name (string-ascii 100)) 
                                 (contact-person (string-ascii 50)) (email (string-ascii 100))
                                 (phone (string-ascii 20)) (address (string-ascii 200))
                                 (tax-id (string-ascii 50)) (payment-terms uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (is-none (get-supplier supplier-id)) err-already-exists)
    (asserts! (> payment-terms u0) err-invalid-amount)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      {
        name: name,
        contact-person: contact-person,
        email: email,
        phone: phone,
        address: address,
        tax-id: tax-id,
        payment-terms: payment-terms,
        active: true,
        verified: false,
        registration-date: stacks-block-height,
        last-updated: stacks-block-height
      }
    )
    
    ;; Initialize metrics
    (map-set supplier-metrics
      { supplier-id: supplier-id }
      {
        total-deliveries: u0,
        on-time-deliveries: u0,
        late-deliveries: u0,
        cancelled-deliveries: u0,
        total-invoice-amount: u0,
        average-quality-rating: u0,
        average-timeliness-rating: u0,
        average-communication-rating: u0,
        average-overall-rating: u0,
        total-ratings: u0,
        last-delivery-date: u0,
        last-updated: stacks-block-height
      }
    )
    
    (var-set total-suppliers (+ (var-get total-suppliers) u1))
    (ok supplier-id)
  )
)

;; Update supplier information
(define-public (update-supplier-info (supplier-id uint) (name (string-ascii 100))
                                    (contact-person (string-ascii 50)) (email (string-ascii 100))
                                    (phone (string-ascii 20)) (address (string-ascii 200))
                                    (payment-terms uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((supplier-data (unwrap! (get-supplier supplier-id) err-not-found)))
      
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier-data {
          name: name,
          contact-person: contact-person,
          email: email,
          phone: phone,
          address: address,
          payment-terms: payment-terms,
          last-updated: stacks-block-height
        })
      )
      
      (ok true)
    )
  )
)

;; Set supplier capability for product category
(define-public (set-supplier-capability (supplier-id uint) (product-category (string-ascii 30))
                                       (lead-time-days uint) (minimum-order-quantity uint)
                                       (price-per-unit uint) (currency (string-ascii 10)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (is-supplier-active supplier-id) err-supplier-inactive)
    
    (map-set supplier-capabilities
      { supplier-id: supplier-id, product-category: product-category }
      {
        can-supply: true,
        lead-time-days: lead-time-days,
        minimum-order-quantity: minimum-order-quantity,
        price-per-unit: price-per-unit,
        currency: currency,
        last-updated: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Create delivery record
(define-public (create-delivery (supplier-id uint) (purchase-order-id uint) (location-id uint)
                               (product-id uint) (quantity-ordered uint) (expected-date uint)
                               (tracking-number (string-ascii 50)))
  (begin
    (asserts! (is-supplier-active supplier-id) err-supplier-inactive)
    (asserts! (> quantity-ordered u0) err-invalid-amount)
    
    (let ((delivery-id (var-get next-delivery-id)))
      
      (map-set deliveries
        { delivery-id: delivery-id }
        {
          supplier-id: supplier-id,
          purchase-order-id: purchase-order-id,
          location-id: location-id,
          product-id: product-id,
          quantity-ordered: quantity-ordered,
          quantity-delivered: u0,
          delivery-date: u0,
          expected-date: expected-date,
          status: "pending",
          tracking-number: tracking-number,
          delivery-notes: "",
          received-by: none,
          confirmed-at: u0
        }
      )
      
      (var-set next-delivery-id (+ delivery-id u1))
      (ok delivery-id)
    )
  )
)

;; Confirm delivery receipt
(define-public (confirm-delivery (delivery-id uint) (quantity-delivered uint) 
                                (delivery-notes (string-ascii 200)))
  (begin
    (let ((delivery-data (unwrap! (get-delivery delivery-id) err-not-found)))
      
      (asserts! (is-eq (get status delivery-data) "pending") err-delivery-not-pending)
      
      (map-set deliveries
        { delivery-id: delivery-id }
        (merge delivery-data {
          quantity-delivered: quantity-delivered,
          delivery-date: stacks-block-height,
          status: (if (is-eq quantity-delivered (get quantity-ordered delivery-data))
                      "delivered"
                      "partial"),
          delivery-notes: delivery-notes,
          received-by: (some tx-sender),
          confirmed-at: stacks-block-height
        })
      )
      
      ;; Update supplier metrics
      (update-supplier-delivery-metrics (get supplier-id delivery-data) 
                                        (get expected-date delivery-data) 
                                        stacks-block-height)
      
      (ok true)
    )
  )
)

;; Create invoice
(define-public (create-invoice (supplier-id uint) (delivery-id uint) (invoice-number (string-ascii 50))
                              (amount uint) (currency (string-ascii 10)) (due-days uint))
  (begin
    (asserts! (is-supplier-active supplier-id) err-supplier-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    
    (let ((invoice-id (var-get next-invoice-id))
          (due-date (+ stacks-block-height due-days)))
      
      (map-set invoices
        { invoice-id: invoice-id }
        {
          supplier-id: supplier-id,
          delivery-id: delivery-id,
          invoice-number: invoice-number,
          amount: amount,
          currency: currency,
          issue-date: stacks-block-height,
          due-date: due-date,
          status: "pending",
          payment-date: u0,
          approved-by: none,
          paid-by: none
        }
      )
      
      (var-set next-invoice-id (+ invoice-id u1))
      (ok invoice-id)
    )
  )
)

;; Approve invoice for payment
(define-public (approve-invoice (invoice-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((invoice-data (unwrap! (get-invoice invoice-id) err-not-found)))
      
      (asserts! (is-eq (get status invoice-data) "pending") err-invalid-status)
      
      (map-set invoices
        { invoice-id: invoice-id }
        (merge invoice-data {
          status: "approved",
          approved-by: (some tx-sender)
        })
      )
      
      (ok true)
    )
  )
)

;; Mark invoice as paid
(define-public (mark-invoice-paid (invoice-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((invoice-data (unwrap! (get-invoice invoice-id) err-not-found)))
      
      (asserts! (is-eq (get status invoice-data) "approved") err-invalid-status)
      
      (map-set invoices
        { invoice-id: invoice-id }
        (merge invoice-data {
          status: "paid",
          payment-date: stacks-block-height,
          paid-by: (some tx-sender)
        })
      )
      
      ;; Update supplier metrics
      (update-supplier-payment-metrics (get supplier-id invoice-data) (get amount invoice-data))
      
      (ok true)
    )
  )
)

;; Rate supplier performance
(define-public (rate-supplier (supplier-id uint) (delivery-id uint) (quality-rating uint)
                             (timeliness-rating uint) (communication-rating uint)
                             (comments (string-ascii 500)))
  (begin
    (asserts! (and (>= quality-rating u1) (<= quality-rating u5)) err-invalid-amount)
    (asserts! (and (>= timeliness-rating u1) (<= timeliness-rating u5)) err-invalid-amount)
    (asserts! (and (>= communication-rating u1) (<= communication-rating u5)) err-invalid-amount)
    (asserts! (is-supplier-active supplier-id) err-supplier-inactive)
    
    (let ((rating-id (var-get next-rating-id))
          (overall-rating (/ (+ quality-rating timeliness-rating communication-rating) u3)))
      
      (map-set supplier-ratings
        { rating-id: rating-id }
        {
          supplier-id: supplier-id,
          delivery-id: delivery-id,
          quality-rating: quality-rating,
          timeliness-rating: timeliness-rating,
          communication-rating: communication-rating,
          overall-rating: overall-rating,
          comments: comments,
          rated-by: tx-sender,
          rating-date: stacks-block-height
        }
      )
      
      ;; Update aggregate ratings
      (update-supplier-rating-metrics supplier-id quality-rating timeliness-rating 
                                      communication-rating overall-rating)
      
      (var-set next-rating-id (+ rating-id u1))
      (ok rating-id)
    )
  )
)

;; Log communication with supplier
(define-public (log-communication (supplier-id uint) (message-type (string-ascii 20))
                                 (subject (string-ascii 100)) (message (string-ascii 500)))
  (begin
    (asserts! (is-supplier-active supplier-id) err-supplier-inactive)
    
    (let ((log-id (var-get next-log-id)))
      
      (map-set communication-log
        { log-id: log-id }
        {
          supplier-id: supplier-id,
          message-type: message-type,
          subject: subject,
          message: message,
          sent-by: tx-sender,
          sent-at: stacks-block-height,
          response: none,
          responded-at: u0
        }
      )
      
      (var-set next-log-id (+ log-id u1))
      (ok log-id)
    )
  )
)

;; Private helper functions

;; Update supplier delivery metrics
(define-private (update-supplier-delivery-metrics (supplier-id uint) (expected-date uint) (actual-date uint))
  (let ((current-metrics (default-to 
                          { total-deliveries: u0, on-time-deliveries: u0, late-deliveries: u0,
                            cancelled-deliveries: u0, total-invoice-amount: u0,
                            average-quality-rating: u0, average-timeliness-rating: u0,
                            average-communication-rating: u0, average-overall-rating: u0,
                            total-ratings: u0, last-delivery-date: u0, last-updated: u0 }
                          (get-supplier-metrics supplier-id)))
        (is-on-time (<= actual-date expected-date)))
    
    (map-set supplier-metrics
      { supplier-id: supplier-id }
      (merge current-metrics {
        total-deliveries: (+ (get total-deliveries current-metrics) u1),
        on-time-deliveries: (if is-on-time 
                               (+ (get on-time-deliveries current-metrics) u1)
                               (get on-time-deliveries current-metrics)),
        late-deliveries: (if is-on-time
                            (get late-deliveries current-metrics)
                            (+ (get late-deliveries current-metrics) u1)),
        last-delivery-date: actual-date,
        last-updated: stacks-block-height
      })
    )
  )
)

;; Update supplier payment metrics
(define-private (update-supplier-payment-metrics (supplier-id uint) (amount uint))
  (let ((current-metrics (unwrap-panic (get-supplier-metrics supplier-id))))
    
    (map-set supplier-metrics
      { supplier-id: supplier-id }
      (merge current-metrics {
        total-invoice-amount: (+ (get total-invoice-amount current-metrics) amount),
        last-updated: stacks-block-height
      })
    )
  )
)

;; Update supplier rating metrics
(define-private (update-supplier-rating-metrics (supplier-id uint) (quality uint) (timeliness uint)
                                               (communication uint) (overall uint))
  (let ((current-metrics (unwrap-panic (get-supplier-metrics supplier-id)))
        (total-ratings (get total-ratings current-metrics))
        (new-total (+ total-ratings u1)))
    
    (map-set supplier-metrics
      { supplier-id: supplier-id }
      (merge current-metrics {
        average-quality-rating: (/ (+ (* (get average-quality-rating current-metrics) total-ratings) quality) new-total),
        average-timeliness-rating: (/ (+ (* (get average-timeliness-rating current-metrics) total-ratings) timeliness) new-total),
        average-communication-rating: (/ (+ (* (get average-communication-rating current-metrics) total-ratings) communication) new-total),
        average-overall-rating: (/ (+ (* (get average-overall-rating current-metrics) total-ratings) overall) new-total),
        total-ratings: new-total,
        last-updated: stacks-block-height
      })
    )
  )
)

;; Admin functions

;; Verify supplier
(define-public (verify-supplier (supplier-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((supplier-data (unwrap! (get-supplier supplier-id) err-not-found)))
      
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier-data { verified: true, last-updated: stacks-block-height })
      )
      
      (ok true)
    )
  )
)

;; Deactivate supplier
(define-public (deactivate-supplier (supplier-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (let ((supplier-data (unwrap! (get-supplier supplier-id) err-not-found)))
      
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier-data { active: false, last-updated: stacks-block-height })
      )
      
      (ok true)
    )
  )
)

;; Update contract admin
(define-public (update-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

