;; Ocean Registry Contract
;; Manages marine resource tracking, species monitoring, and sustainable fishing quotas

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_INPUT (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_INSUFFICIENT_QUOTA (err u104))
(define-constant ERR_ZONE_CLOSED (err u105))

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var next-species-id uint u1)
(define-data-var next-zone-id uint u1)
(define-data-var next-permit-id uint u1)

;; Species data structure
(define-map species-registry
  uint ;; species-id
  {
    name: (string-ascii 50),
    scientific-name: (string-ascii 80),
    population-estimate: uint,
    conservation-status: (string-ascii 20),
    min-size: uint,
    breeding-season-start: uint,
    breeding-season-end: uint,
    is-protected: bool,
    last-updated: uint
  }
)

;; Ocean zones mapping
(define-map ocean-zones
  uint ;; zone-id
  {
    name: (string-ascii 50),
    latitude: int,
    longitude: int,
    radius-km: uint,
    zone-type: (string-ascii 30),
    is-protected: bool,
    daily-quota: uint,
    current-catch: uint,
    last-reset: uint,
    created-by: principal
  }
)

;; Fishing permits
(define-map fishing-permits
  uint ;; permit-id
  {
    holder: principal,
    zone-id: uint,
    species-id: uint,
    quota-allocated: uint,
    quota-used: uint,
    valid-from: uint,
    valid-until: uint,
    is-active: bool,
    permit-type: (string-ascii 20)
  }
)

;; Catch reports
(define-map catch-reports
  { reporter: principal, block-height: uint }
  {
    zone-id: uint,
    species-id: uint,
    quantity: uint,
    catch-method: (string-ascii 30),
    fish-size-avg: uint,
    timestamp: uint,
    verified: bool
  }
)

;; Species name to ID mapping for easy lookup
(define-map species-name-to-id (string-ascii 50) uint)

;; Zone name to ID mapping
(define-map zone-name-to-id (string-ascii 50) uint)

;; User fishing statistics
(define-map fisher-stats
  principal
  {
    total-catch: uint,
    active-permits: uint,
    compliance-score: uint,
    last-activity: uint
  }
)

;; Public functions

;; Register a new marine species
(define-public (register-species 
    (name (string-ascii 50))
    (scientific-name (string-ascii 80))
    (population-estimate uint)
    (conservation-status (string-ascii 20))
    (min-size uint)
    (breeding-start uint)
    (breeding-end uint)
    (is-protected bool))
  (let ((species-id (var-get next-species-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? species-name-to-id name)) ERR_ALREADY_EXISTS)
    (map-set species-registry species-id {
      name: name,
      scientific-name: scientific-name,
      population-estimate: population-estimate,
      conservation-status: conservation-status,
      min-size: min-size,
      breeding-season-start: breeding-start,
      breeding-season-end: breeding-end,
      is-protected: is-protected,
      last-updated: stacks-block-height
    })
    (map-set species-name-to-id name species-id)
    (var-set next-species-id (+ species-id u1))
    (ok species-id)
  )
)

;; Register a new ocean zone
(define-public (register-zone
    (name (string-ascii 50))
    (latitude int)
    (longitude int)
    (radius-km uint)
    (zone-type (string-ascii 30))
    (is-protected bool)
    (daily-quota uint))
  (let ((zone-id (var-get next-zone-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? zone-name-to-id name)) ERR_ALREADY_EXISTS)
    (map-set ocean-zones zone-id {
      name: name,
      latitude: latitude,
      longitude: longitude,
      radius-km: radius-km,
      zone-type: zone-type,
      is-protected: is-protected,
      daily-quota: daily-quota,
      current-catch: u0,
      last-reset: stacks-block-height,
      created-by: tx-sender
    })
    (map-set zone-name-to-id name zone-id)
    (var-set next-zone-id (+ zone-id u1))
    (ok zone-id)
  )
)

;; Issue a fishing permit
(define-public (issue-permit
    (holder principal)
    (zone-id uint)
    (species-id uint)
    (quota-allocated uint)
    (valid-duration uint)
    (permit-type (string-ascii 20)))
  (let ((permit-id (var-get next-permit-id))
        (zone-data (map-get? ocean-zones zone-id))
        (species-data (map-get? species-registry species-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-some zone-data) ERR_NOT_FOUND)
    (asserts! (is-some species-data) ERR_NOT_FOUND)
    (asserts! (not (get is-protected (unwrap-panic species-data))) ERR_ZONE_CLOSED)
    (map-set fishing-permits permit-id {
      holder: holder,
      zone-id: zone-id,
      species-id: species-id,
      quota-allocated: quota-allocated,
      quota-used: u0,
      valid-from: stacks-block-height,
      valid-until: (+ stacks-block-height valid-duration),
      is-active: true,
      permit-type: permit-type
    })
    (var-set next-permit-id (+ permit-id u1))
    (update-fisher-permits holder)
    (ok permit-id)
  )
)

;; Report a catch
(define-public (report-catch
    (zone-id uint)
    (species-id uint)
    (quantity uint)
    (catch-method (string-ascii 30))
    (avg-size uint))
  (let ((zone-data (map-get? ocean-zones zone-id))
        (species-data (map-get? species-registry species-id)))
    (asserts! (is-some zone-data) ERR_NOT_FOUND)
    (asserts! (is-some species-data) ERR_NOT_FOUND)
    (asserts! (> quantity u0) ERR_INVALID_INPUT)
    (asserts! (not (get is-protected (unwrap-panic zone-data))) ERR_ZONE_CLOSED)
    (asserts! (>= avg-size (get min-size (unwrap-panic species-data))) ERR_INVALID_INPUT)
    (asserts! (has-valid-permit tx-sender zone-id species-id quantity) ERR_UNAUTHORIZED)
    (map-set catch-reports 
      { reporter: tx-sender, block-height: stacks-block-height }
      {
        zone-id: zone-id,
        species-id: species-id,
        quantity: quantity,
        catch-method: catch-method,
        fish-size-avg: avg-size,
        timestamp: stacks-block-height,
        verified: false
      }
    )
    (update-zone-catch zone-id quantity)
    (update-permit-usage tx-sender zone-id species-id quantity)
    (update-fisher-catch tx-sender quantity)
    (ok true)
  )
)

;; Verify a catch report (admin only)
(define-public (verify-catch-report (reporter principal) (report-height uint))
  (let ((report-data (map-get? catch-reports { reporter: reporter, block-height: report-height })))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-some report-data) ERR_NOT_FOUND)
    (map-set catch-reports
      { reporter: reporter, block-height: report-height }
      (merge (unwrap-panic report-data) { verified: true })
    )
    (ok true)
  )
)

;; Update species population estimate
(define-public (update-species-population (species-id uint) (new-population uint))
  (let ((species-data (map-get? species-registry species-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-some species-data) ERR_NOT_FOUND)
    (map-set species-registry species-id
      (merge (unwrap-panic species-data) 
        { population-estimate: new-population, last-updated: stacks-block-height }
      )
    )
    (ok true)
  )
)

;; Read-only functions

;; Get species information
(define-read-only (get-species (species-id uint))
  (map-get? species-registry species-id)
)

;; Get zone information
(define-read-only (get-zone (zone-id uint))
  (map-get? ocean-zones zone-id)
)

;; Get permit information
(define-read-only (get-permit (permit-id uint))
  (map-get? fishing-permits permit-id)
)

;; Get catch report
(define-read-only (get-catch-report (reporter principal) (report-height uint))
  (map-get? catch-reports { reporter: reporter, block-height: report-height })
)

;; Get fisher statistics
(define-read-only (get-fisher-stats (fisher principal))
  (map-get? fisher-stats fisher)
)

;; Get species ID by name
(define-read-only (get-species-id (name (string-ascii 50)))
  (map-get? species-name-to-id name)
)

;; Get zone ID by name
(define-read-only (get-zone-id (name (string-ascii 50)))
  (map-get? zone-name-to-id name)
)

;; Check if fishing is allowed in breeding season
(define-read-only (is-breeding-season (species-id uint))
  (match (map-get? species-registry species-id)
    species-data
      (let ((current-time (mod stacks-block-height u365))) ;; Simplified seasonal check
        (and 
          (>= current-time (get breeding-season-start species-data))
          (<= current-time (get breeding-season-end species-data))
        )
      )
    false
  )
)

;; Get current zone quota status
(define-read-only (get-zone-quota-status (zone-id uint))
  (match (map-get? ocean-zones zone-id)
    zone-data
      (some {
        daily-quota: (get daily-quota zone-data),
        current-catch: (get current-catch zone-data),
        remaining-quota: (- (get daily-quota zone-data) (get current-catch zone-data)),
        last-reset: (get last-reset zone-data)
      })
    none
  )
)

;; Private functions

;; Check if user has valid permit for specific catch
(define-private (has-valid-permit (user principal) (zone-id uint) (species-id uint) (quantity uint))
  (let ((permit-data (find-valid-permit user zone-id species-id)))
    (match permit-data
      permit
        (and
          (get is-active permit)
          (<= stacks-block-height (get valid-until permit))
          (>= (- (get quota-allocated permit) (get quota-used permit)) quantity)
        )
      false
    )
  )
)

;; Find valid permit for user
(define-private (find-valid-permit (user principal) (zone-id uint) (species-id uint))
  ;; Simplified permit lookup - in practice would iterate through permits
  (map-get? fishing-permits u1) ;; Placeholder - would need proper permit search
)

;; Update zone catch totals
(define-private (update-zone-catch (zone-id uint) (quantity uint))
  (match (map-get? ocean-zones zone-id)
    zone-data
      (map-set ocean-zones zone-id
        (merge zone-data { current-catch: (+ (get current-catch zone-data) quantity) })
      )
    false
  )
)

;; Update permit usage
(define-private (update-permit-usage (user principal) (zone-id uint) (species-id uint) (quantity uint))
  ;; Simplified - would find and update specific permit
  true
)

;; Update fisher catch statistics
(define-private (update-fisher-catch (fisher principal) (quantity uint))
  (let ((current-stats (default-to { total-catch: u0, active-permits: u0, compliance-score: u100, last-activity: u0 }
                         (map-get? fisher-stats fisher))))
    (map-set fisher-stats fisher
      (merge current-stats {
        total-catch: (+ (get total-catch current-stats) quantity),
        last-activity: stacks-block-height
      })
    )
  )
)

;; Update fisher permit count
(define-private (update-fisher-permits (fisher principal))
  (let ((current-stats (default-to { total-catch: u0, active-permits: u0, compliance-score: u100, last-activity: u0 }
                         (map-get? fisher-stats fisher))))
    (map-set fisher-stats fisher
      (merge current-stats {
        active-permits: (+ (get active-permits current-stats) u1)
      })
    )
  )
)

