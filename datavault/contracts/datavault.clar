;; Data Vault - Decentralized Data Storage & Monetization Protocol
;; Store, share, and monetize data with encryption and access control

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-insufficient-funds (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-not-found (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-expired (err u105))
(define-constant err-invalid-access (err u106))
(define-constant err-max-reached (err u107))
(define-constant err-invalid-duration (err u108))
(define-constant err-paused (err u109))

;; Storage Pricing
(define-constant base-storage-fee u1000000) ;; 1 STX per data entry
(define-constant premium-storage-fee u5000000) ;; 5 STX for encrypted premium storage
(define-constant access-fee-rate u100) ;; 1% of data value for access
(define-constant subscription-fee u10000000) ;; 10 STX monthly
(define-constant sharing-reward-rate u200) ;; 2% reward for data sharing

;; Limits
(define-constant max-data-per-user u1000)
(define-constant max-access-grants u100)
(define-constant max-categories u50)
(define-constant min-data-value u100000) ;; 0.1 STX minimum
(define-constant encryption-levels u5)

;; Data Variables
(define-data-var data-counter uint u0)
(define-data-var total-data-stored uint u0)
(define-data-var total-data-value uint u0)
(define-data-var total-access-granted uint u0)
(define-data-var category-counter uint u0)
(define-data-var platform-revenue uint u0)
(define-data-var reward-pool uint u0)
(define-data-var paused bool false)

;; Data Registry
(define-map data-registry
    uint ;; data-id
    {
        owner: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        category: uint,
        data-hash: (buff 32),
        storage-uri: (string-ascii 256),
        encryption-level: uint,
        value: uint,
        access-count: uint,
        created-at: uint,
        expires-at: uint,
        is-public: bool,
        is-monetized: bool
    }
)

;; Access Control
(define-map access-control
    { data-id: uint, user: principal }
    {
        has-access: bool,
        access-type: (string-ascii 20), ;; read, write, admin
        granted-at: uint,
        expires-at: uint,
        access-count: uint,
        paid: uint
    }
)

;; User Profiles
(define-map user-profiles
    principal
    {
        data-count: uint,
        total-earned: uint,
        total-spent: uint,
        reputation: uint,
        subscription-until: uint,
        storage-used: uint,
        joined-at: uint
    }
)

;; Categories
(define-map categories
    uint ;; category-id
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        data-count: uint,
        total-value: uint
    }
)

;; Data Marketplace
(define-map marketplace-listings
    uint ;; data-id
    {
        price: uint,
        license-type: (string-ascii 50),
        max-buyers: uint,
        current-buyers: uint,
        royalty-percent: uint,
        listed-at: uint,
        active: bool
    }
)

;; Subscriptions
(define-map subscriptions
    { subscriber: principal, provider: principal }
    {
        tier: uint,
        price: uint,
        started-at: uint,
        expires-at: uint,
        auto-renew: bool,
        data-access: (list 100 uint)
    }
)

;; Analytics
(define-map data-analytics
    uint ;; data-id
    {
        views: uint,
        purchases: uint,
        average-rating: uint,
        total-revenue: uint,
        last-accessed: uint
    }
)

;; Private Functions
(define-private (calculate-storage-fee (encryption-level uint))
    (if (> encryption-level u0)
        premium-storage-fee
        base-storage-fee
    )
)

(define-private (calculate-access-fee (data-value uint))
    (/ (* data-value access-fee-rate) u10000)
)

(define-private (calculate-royalty (amount uint) (royalty-percent uint))
    (/ (* amount royalty-percent) u10000)
)

(define-private (update-user-reputation (user principal) (points uint))
    (match (map-get? user-profiles user)
        profile
        (map-set user-profiles user
            (merge profile {
                reputation: (+ (get reputation profile) points)
            })
        )
        false
    )
)

;; Read-Only Functions
(define-read-only (get-data (data-id uint))
    (map-get? data-registry data-id)
)

(define-read-only (get-user-profile (user principal))
    (default-to
        {
            data-count: u0,
            total-earned: u0,
            total-spent: u0,
            reputation: u0,
            subscription-until: u0,
            storage-used: u0,
            joined-at: u0
        }
        (map-get? user-profiles user)
    )
)

(define-read-only (has-access (data-id uint) (user principal))
    (match (map-get? access-control { data-id: data-id, user: user })
        access-info
        (and (get has-access access-info)
             (> (get expires-at access-info) u1))
        false
    )
)

(define-read-only (get-category (category-id uint))
    (map-get? categories category-id)
)

(define-read-only (get-marketplace-listing (data-id uint))
    (map-get? marketplace-listings data-id)
)

(define-read-only (get-data-analytics (data-id uint))
    (default-to
        {
            views: u0,
            purchases: u0,
            average-rating: u0,
            total-revenue: u0,
            last-accessed: u0
        }
        (map-get? data-analytics data-id)
    )
)

(define-read-only (get-platform-stats)
    {
        total-data: (var-get total-data-stored),
        total-value: (var-get total-data-value),
        total-access: (var-get total-access-granted),
        platform-revenue: (var-get platform-revenue),
        reward-pool: (var-get reward-pool)
    }
)

;; Public Functions

;; Store Data
(define-public (store-data 
    (title (string-ascii 100)) 
    (description (string-ascii 500)) 
    (category uint) 
    (data-hash (buff 32)) 
    (storage-uri (string-ascii 256)) 
    (encryption-level uint) 
    (value uint) 
    (is-public bool))
    (let
        (
            (owner tx-sender)
            (data-id (+ (var-get data-counter) u1))
            (storage-fee (calculate-storage-fee encryption-level))
            (user-profile (get-user-profile owner))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (<= encryption-level encryption-levels) err-invalid-amount)
        (asserts! (>= value min-data-value) err-invalid-amount)
        (asserts! (< (get data-count user-profile) max-data-per-user) err-max-reached)
        (asserts! (>= (stx-get-balance owner) storage-fee) err-insufficient-funds)
        
        ;; Payment
        (try! (stx-transfer? storage-fee owner (as-contract tx-sender)))
        
        ;; Store data
        (map-set data-registry data-id {
            owner: owner,
            title: title,
            description: description,
            category: category,
            data-hash: data-hash,
            storage-uri: storage-uri,
            encryption-level: encryption-level,
            value: value,
            access-count: u0,
            created-at: u1,
            expires-at: (+ u1 u52560), ;; 1 year default
            is-public: is-public,
            is-monetized: false
        })
        
        ;; Grant owner full access
        (map-set access-control
            { data-id: data-id, user: owner }
            {
                has-access: true,
                access-type: "admin",
                granted-at: u1,
                expires-at: u999999999,
                access-count: u0,
                paid: u0
            }
        )
        
        ;; Update user profile
        (map-set user-profiles owner {
            data-count: (+ (get data-count user-profile) u1),
            total-earned: (get total-earned user-profile),
            total-spent: (+ (get total-spent user-profile) storage-fee),
            reputation: (+ (get reputation user-profile) u10),
            subscription-until: (get subscription-until user-profile),
            storage-used: (+ (get storage-used user-profile) u1),
            joined-at: (if (is-eq (get joined-at user-profile) u0) u1 (get joined-at user-profile))
        })
        
        ;; Update category
        (match (map-get? categories category)
            cat
            (map-set categories category
                (merge cat {
                    data-count: (+ (get data-count cat) u1),
                    total-value: (+ (get total-value cat) value)
                })
            )
            false
        )
        
        ;; Update globals
        (var-set data-counter data-id)
        (var-set total-data-stored (+ (var-get total-data-stored) u1))
        (var-set total-data-value (+ (var-get total-data-value) value))
        (var-set platform-revenue (+ (var-get platform-revenue) storage-fee))
        
        (ok data-id)
    )
)

;; Grant Access
(define-public (grant-access (data-id uint) (user principal) (access-type (string-ascii 20)) (duration uint))
    (let
        (
            (owner tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
        )
        ;; Validations
        (asserts! (is-eq owner (get owner data)) err-unauthorized)
        (asserts! (> duration u0) err-invalid-duration)
        
        ;; Grant access
        (map-set access-control
            { data-id: data-id, user: user }
            {
                has-access: true,
                access-type: access-type,
                granted-at: u1,
                expires-at: (+ u1 duration),
                access-count: u0,
                paid: u0
            }
        )
        
        ;; Update data access count
        (map-set data-registry data-id
            (merge data {
                access-count: (+ (get access-count data) u1)
            })
        )
        
        (var-set total-access-granted (+ (var-get total-access-granted) u1))
        
        (ok true)
    )
)

;; Purchase Access
(define-public (purchase-access (data-id uint) (duration uint))
    (let
        (
            (buyer tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
            (owner (get owner data))
            (access-fee (calculate-access-fee (get value data)))
            (owner-profile (get-user-profile owner))
            (buyer-profile (get-user-profile buyer))
        )
        ;; Validations
        (asserts! (not (is-eq buyer owner)) err-invalid-access)
        (asserts! (> duration u0) err-invalid-duration)
        (asserts! (>= (stx-get-balance buyer) access-fee) err-insufficient-funds)
        
        ;; Payment - 98% to owner, 2% platform fee
        (let
            (
                (platform-fee (/ (* access-fee u200) u10000))
                (owner-payment (- access-fee platform-fee))
            )
            (try! (stx-transfer? owner-payment buyer owner))
            (try! (stx-transfer? platform-fee buyer (as-contract tx-sender)))
            
            ;; Grant access
            (map-set access-control
                { data-id: data-id, user: buyer }
                {
                    has-access: true,
                    access-type: "read",
                    granted-at: u1,
                    expires-at: (+ u1 duration),
                    access-count: u0,
                    paid: access-fee
                }
            )
            
            ;; Update profiles
            (map-set user-profiles owner
                (merge owner-profile {
                    total-earned: (+ (get total-earned owner-profile) owner-payment)
                })
            )
            
            (map-set user-profiles buyer
                (merge buyer-profile {
                    total-spent: (+ (get total-spent buyer-profile) access-fee)
                })
            )
            
            ;; Update analytics
            (match (map-get? data-analytics data-id)
                analytics
                (map-set data-analytics data-id
                    (merge analytics {
                        purchases: (+ (get purchases analytics) u1),
                        total-revenue: (+ (get total-revenue analytics) access-fee),
                        last-accessed: u1
                    })
                )
                (map-set data-analytics data-id {
                    views: u0,
                    purchases: u1,
                    average-rating: u0,
                    total-revenue: access-fee,
                    last-accessed: u1
                })
            )
            
            ;; Update globals
            (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
            (var-set total-access-granted (+ (var-get total-access-granted) u1))
            
            (ok true)
        )
    )
)

;; List on Marketplace
(define-public (list-on-marketplace 
    (data-id uint) 
    (price uint) 
    (license-type (string-ascii 50)) 
    (max-buyers uint) 
    (royalty-percent uint))
    (let
        (
            (owner tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
        )
        ;; Validations
        (asserts! (is-eq owner (get owner data)) err-unauthorized)
        (asserts! (> price u0) err-invalid-amount)
        (asserts! (> max-buyers u0) err-invalid-amount)
        (asserts! (<= royalty-percent u5000) err-invalid-amount) ;; Max 50% royalty
        
        ;; List on marketplace
        (map-set marketplace-listings data-id {
            price: price,
            license-type: license-type,
            max-buyers: max-buyers,
            current-buyers: u0,
            royalty-percent: royalty-percent,
            listed-at: u1,
            active: true
        })
        
        ;; Update data as monetized
        (map-set data-registry data-id
            (merge data {
                is-monetized: true,
                value: price
            })
        )
        
        (ok true)
    )
)

;; Buy from Marketplace
(define-public (buy-from-marketplace (data-id uint))
    (let
        (
            (buyer tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
            (listing (unwrap! (map-get? marketplace-listings data-id) err-not-found))
            (owner (get owner data))
            (price (get price listing))
            (owner-profile (get-user-profile owner))
            (buyer-profile (get-user-profile buyer))
        )
        ;; Validations
        (asserts! (get active listing) err-invalid-access)
        (asserts! (not (is-eq buyer owner)) err-invalid-access)
        (asserts! (< (get current-buyers listing) (get max-buyers listing)) err-max-reached)
        (asserts! (>= (stx-get-balance buyer) price) err-insufficient-funds)
        
        ;; Payment with platform fee
        (let
            (
                (platform-fee (/ (* price u200) u10000)) ;; 2% platform fee
                (owner-payment (- price platform-fee))
            )
            (try! (stx-transfer? owner-payment buyer owner))
            (try! (stx-transfer? platform-fee buyer (as-contract tx-sender)))
            
            ;; Grant permanent access
            (map-set access-control
                { data-id: data-id, user: buyer }
                {
                    has-access: true,
                    access-type: "licensed",
                    granted-at: u1,
                    expires-at: u999999999,
                    access-count: u0,
                    paid: price
                }
            )
            
            ;; Update listing
            (map-set marketplace-listings data-id
                (merge listing {
                    current-buyers: (+ (get current-buyers listing) u1),
                    active: (< (+ (get current-buyers listing) u1) (get max-buyers listing))
                })
            )
            
            ;; Update profiles
            (map-set user-profiles owner
                (merge owner-profile {
                    total-earned: (+ (get total-earned owner-profile) owner-payment),
                    reputation: (+ (get reputation owner-profile) u5)
                })
            )
            
            (map-set user-profiles buyer
                (merge buyer-profile {
                    total-spent: (+ (get total-spent buyer-profile) price),
                    data-count: (+ (get data-count buyer-profile) u1)
                })
            )
            
            ;; Update analytics
            (match (map-get? data-analytics data-id)
                analytics
                (map-set data-analytics data-id
                    (merge analytics {
                        purchases: (+ (get purchases analytics) u1),
                        total-revenue: (+ (get total-revenue analytics) price)
                    })
                )
                (map-set data-analytics data-id {
                    views: u0,
                    purchases: u1,
                    average-rating: u0,
                    total-revenue: price,
                    last-accessed: u1
                })
            )
            
            ;; Update globals
            (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
            
            (ok true)
        )
    )
)

;; Subscribe to Provider
(define-public (subscribe-to-provider (provider principal) (tier uint) (duration uint))
    (let
        (
            (subscriber tx-sender)
            (price (* subscription-fee tier))
        )
        ;; Validations
        (asserts! (not (is-eq subscriber provider)) err-invalid-access)
        (asserts! (> duration u0) err-invalid-duration)
        (asserts! (<= tier u3) err-invalid-amount)
        (asserts! (>= (stx-get-balance subscriber) price) err-insufficient-funds)
        
        ;; Payment
        (try! (stx-transfer? price subscriber provider))
        
        ;; Create subscription
        (map-set subscriptions
            { subscriber: subscriber, provider: provider }
            {
                tier: tier,
                price: price,
                started-at: u1,
                expires-at: (+ u1 duration),
                auto-renew: false,
                data-access: (list)
            }
        )
        
        (ok true)
    )
)

;; Update Data
(define-public (update-data 
    (data-id uint) 
    (new-hash (buff 32)) 
    (new-uri (string-ascii 256)) 
    (new-value uint))
    (let
        (
            (owner tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
        )
        ;; Validations
        (asserts! (is-eq owner (get owner data)) err-unauthorized)
        (asserts! (>= new-value min-data-value) err-invalid-amount)
        
        ;; Update data
        (map-set data-registry data-id
            (merge data {
                data-hash: new-hash,
                storage-uri: new-uri,
                value: new-value
            })
        )
        
        (ok true)
    )
)

;; Revoke Access
(define-public (revoke-access (data-id uint) (user principal))
    (let
        (
            (owner tx-sender)
            (data (unwrap! (map-get? data-registry data-id) err-not-found))
            (access (unwrap! (map-get? access-control { data-id: data-id, user: user }) err-not-found))
        )
        ;; Validations
        (asserts! (is-eq owner (get owner data)) err-unauthorized)
        (asserts! (not (is-eq user owner)) err-invalid-access)
        
        ;; Revoke access
        (map-set access-control
            { data-id: data-id, user: user }
            (merge access {
                has-access: false,
                expires-at: u1
            })
        )
        
        (ok true)
    )
)

;; Admin Functions

;; Create Category
(define-public (create-category (name (string-ascii 50)) (description (string-ascii 200)))
    (let
        (
            (category-id (+ (var-get category-counter) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        
        (map-set categories category-id {
            name: name,
            description: description,
            data-count: u0,
            total-value: u0
        })
        
        (var-set category-counter category-id)
        (ok category-id)
    )
)

;; Pause/Resume
(define-public (set-pause-state (pause bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (var-set paused pause)
        (ok pause)
    )
)

;; Withdraw Platform Fees
(define-public (withdraw-fees (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (asserts! (<= amount (var-get platform-revenue)) err-insufficient-funds)
        
        (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
        (var-set platform-revenue (- (var-get platform-revenue) amount))
        
        (ok amount)
    )
)