;; Sedation Monitor Contract
;; Patient safety platform for nitrous oxide sedation monitoring in dental procedures

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-session (err u102))
(define-constant err-not-found (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-invalid-vitals (err u106))

;; Session status types
(define-constant status-in-progress u1)
(define-constant status-completed u2)
(define-constant status-terminated u3)

;; Sedation depth levels
(define-constant depth-minimal u1)
(define-constant depth-moderate u2)
(define-constant depth-deep u3)

;; Data Variables
(define-data-var session-counter uint u0)
(define-data-var vitals-counter uint u0)

;; Data Maps
(define-map authorized-providers principal bool)
(define-map authorized-monitors principal bool)

(define-map sedation-sessions
  uint
  {
    provider: principal,
    monitor: principal,
    patient-id: (string-ascii 50),
    procedure-type: (string-ascii 100),
    start-timestamp: uint,
    end-timestamp: (optional uint),
    nitrous-concentration: uint,
    oxygen-concentration: uint,
    status: uint,
    vitals-count: uint,
    notes: (string-utf8 500)
  }
)

(define-map vital-signs
  uint
  {
    session-id: uint,
    measurement-timestamp: uint,
    heart-rate: uint,
    blood-pressure-systolic: uint,
    blood-pressure-diastolic: uint,
    oxygen-saturation: uint,
    respiratory-rate: uint,
    sedation-depth: uint,
    recorded-by: principal
  }
)

(define-map provider-stats
  principal
  {
    total-sessions: uint,
    total-vitals-recorded: uint,
    registration-timestamp: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-provider (provider principal))
  (default-to false (map-get? authorized-providers provider))
)

(define-private (is-authorized-monitor (monitor principal))
  (default-to false (map-get? authorized-monitors monitor))
)

(define-private (is-valid-sedation-depth (depth uint))
  (or (is-eq depth depth-minimal)
      (or (is-eq depth depth-moderate)
          (is-eq depth depth-deep)))
)

;; Public Functions

;; Register authorized provider
(define-public (register-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-none (map-get? provider-stats provider)) err-already-exists)
    (map-set authorized-providers provider true)
    (map-set provider-stats provider {
      total-sessions: u0,
      total-vitals-recorded: u0,
      registration-timestamp: block-height
    })
    (ok true)
  )
)

;; Register authorized monitor
(define-public (register-monitor (monitor principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-monitors monitor true)
    (map-set provider-stats monitor {
      total-sessions: u0,
      total-vitals-recorded: u0,
      registration-timestamp: block-height
    })
    (ok true)
  )
)

;; Revoke provider authorization
(define-public (revoke-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-delete authorized-providers provider)
    (ok true)
  )
)

;; Revoke monitor authorization
(define-public (revoke-monitor (monitor principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-delete authorized-monitors monitor)
    (ok true)
  )
)

;; Start sedation session
(define-public (start-sedation-session
  (monitor principal)
  (patient-id (string-ascii 50))
  (procedure-type (string-ascii 100))
  (nitrous-concentration uint)
  (oxygen-concentration uint)
  (notes (string-utf8 500))
)
  (let
    (
      (session-id (+ (var-get session-counter) u1))
      (provider tx-sender)
    )
    (asserts! (is-authorized-provider provider) err-not-authorized)
    (asserts! (is-authorized-monitor monitor) err-not-authorized)
    (asserts! (<= nitrous-concentration u70) err-invalid-session)
    (asserts! (>= oxygen-concentration u30) err-invalid-session)
    (asserts! (is-eq (+ nitrous-concentration oxygen-concentration) u100) err-invalid-session)
    
    (map-set sedation-sessions session-id {
      provider: provider,
      monitor: monitor,
      patient-id: patient-id,
      procedure-type: procedure-type,
      start-timestamp: block-height,
      end-timestamp: none,
      nitrous-concentration: nitrous-concentration,
      oxygen-concentration: oxygen-concentration,
      status: status-in-progress,
      vitals-count: u0,
      notes: notes
    })
    
    ;; Update provider statistics
    (match (map-get? provider-stats provider)
      stats (map-set provider-stats provider {
        total-sessions: (+ (get total-sessions stats) u1),
        total-vitals-recorded: (get total-vitals-recorded stats),
        registration-timestamp: (get registration-timestamp stats)
      })
      false
    )
    
    (var-set session-counter session-id)
    (ok session-id)
  )
)

;; Record vital signs
(define-public (record-vital-signs
  (session-id uint)
  (heart-rate uint)
  (bp-systolic uint)
  (bp-diastolic uint)
  (oxygen-saturation uint)
  (respiratory-rate uint)
  (sedation-depth uint)
)
  (let
    (
      (vitals-id (+ (var-get vitals-counter) u1))
      (recorder tx-sender)
    )
    (asserts! (or (is-authorized-provider recorder) (is-authorized-monitor recorder)) err-not-authorized)
    (asserts! (is-valid-sedation-depth sedation-depth) err-invalid-vitals)
    (asserts! (>= oxygen-saturation u90) err-invalid-vitals)
    (asserts! (and (>= heart-rate u40) (<= heart-rate u200)) err-invalid-vitals)
    (asserts! (and (>= bp-systolic u80) (<= bp-systolic u200)) err-invalid-vitals)
    (asserts! (and (>= respiratory-rate u8) (<= respiratory-rate u30)) err-invalid-vitals)
    
    (match (map-get? sedation-sessions session-id)
      session
        (begin
          (asserts! (is-eq (get status session) status-in-progress) err-invalid-status)
          
          (map-set vital-signs vitals-id {
            session-id: session-id,
            measurement-timestamp: block-height,
            heart-rate: heart-rate,
            blood-pressure-systolic: bp-systolic,
            blood-pressure-diastolic: bp-diastolic,
            oxygen-saturation: oxygen-saturation,
            respiratory-rate: respiratory-rate,
            sedation-depth: sedation-depth,
            recorded-by: recorder
          })
          
          ;; Update session vitals count
          (map-set sedation-sessions session-id
            (merge session { vitals-count: (+ (get vitals-count session) u1) })
          )
          
          ;; Update recorder statistics
          (match (map-get? provider-stats recorder)
            stats (map-set provider-stats recorder {
              total-sessions: (get total-sessions stats),
              total-vitals-recorded: (+ (get total-vitals-recorded stats) u1),
              registration-timestamp: (get registration-timestamp stats)
            })
            false
          )
          
          (var-set vitals-counter vitals-id)
          (ok vitals-id)
        )
      err-not-found
    )
  )
)

;; Complete sedation session
(define-public (complete-session (session-id uint))
  (let
    (
      (provider tx-sender)
    )
    (asserts! (is-authorized-provider provider) err-not-authorized)
    
    (match (map-get? sedation-sessions session-id)
      session
        (begin
          (asserts! (is-eq (get provider session) provider) err-not-authorized)
          (asserts! (is-eq (get status session) status-in-progress) err-invalid-status)
          (asserts! (>= (get vitals-count session) u3) err-invalid-session)
          
          (map-set sedation-sessions session-id
            (merge session {
              status: status-completed,
              end-timestamp: (some block-height)
            })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

;; Terminate sedation session (emergency)
(define-public (terminate-session (session-id uint))
  (let
    (
      (provider tx-sender)
    )
    (asserts! (is-authorized-provider provider) err-not-authorized)
    
    (match (map-get? sedation-sessions session-id)
      session
        (begin
          (asserts! (is-eq (get provider session) provider) err-not-authorized)
          (asserts! (is-eq (get status session) status-in-progress) err-invalid-status)
          
          (map-set sedation-sessions session-id
            (merge session {
              status: status-terminated,
              end-timestamp: (some block-height)
            })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

;; Read-only Functions

(define-read-only (get-session (session-id uint))
  (map-get? sedation-sessions session-id)
)

(define-read-only (get-vital-signs (vitals-id uint))
  (map-get? vital-signs vitals-id)
)

(define-read-only (get-provider-stats (provider principal))
  (map-get? provider-stats provider)
)

(define-read-only (is-provider-authorized (provider principal))
  (is-authorized-provider provider)
)

(define-read-only (is-monitor-authorized (monitor principal))
  (is-authorized-monitor monitor)
)

(define-read-only (get-session-count)
  (var-get session-counter)
)

(define-read-only (get-vitals-count)
  (var-get vitals-counter)
)

(define-read-only (get-contract-owner)
  contract-owner
)


;; title: sedation-monitor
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

