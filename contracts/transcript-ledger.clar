;; Student Transcript Ledger Smart Contract
;; A blockchain-based system for issuing and verifying academic credentials

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-institution-not-found (err u102))
(define-constant err-institution-exists (err u103))
(define-constant err-transcript-not-found (err u104))
(define-constant err-transcript-exists (err u105))
(define-constant err-invalid-data (err u106))
(define-constant err-not-institution-admin (err u107))
(define-constant err-transcript-revoked (err u108))
(define-constant err-access-denied (err u109))
(define-constant err-institution-inactive (err u110))
(define-constant err-invalid-gpa (err u111))
(define-constant err-invalid-credits (err u112))
(define-constant err-student-mismatch (err u113))

;; Data Variables
(define-data-var institution-counter uint u0)
(define-data-var transcript-counter uint u0)
(define-data-var total-verifications uint u0)

;; Data Maps

;; Institution registry
(define-map institutions
  { institution-id: uint }
  {
    name: (string-ascii 100),
    country: (string-ascii 50),
    accreditation-body: (string-ascii 100),
    administrator: principal,
    registration-block: uint,
    is-active: bool,
    total-transcripts-issued: uint,
    reputation-score: uint
  }
)

;; Institution administrators mapping
(define-map institution-admins
  { admin: principal }
  { institution-id: uint }
)

;; Transcript records
(define-map transcripts
  { transcript-id: uint }
  {
    student: principal,
    institution-id: uint,
    degree-type: (string-ascii 50),
    major: (string-ascii 100),
    graduation-date: uint,
    gpa: uint,
    total-credits: uint,
    issued-block: uint,
    is-revoked: bool,
    revocation-reason: (optional (string-ascii 200)),
    verification-count: uint
  }
)

;; Course records for transcripts
(define-map course-records
  { transcript-id: uint, course-index: uint }
  {
    course-code: (string-ascii 20),
    course-name: (string-ascii 100),
    credits: uint,
    grade: (string-ascii 5),
    semester: (string-ascii 20),
    year: uint
  }
)

;; Track number of courses per transcript
(define-map transcript-course-count
  { transcript-id: uint }
  { count: uint }
)

;; Student transcript ownership
(define-map student-transcripts
  { student: principal, index: uint }
  { transcript-id: uint }
)

;; Track number of transcripts per student
(define-map student-transcript-count
  { student: principal }
  { count: uint }
)

;; Access permissions for third parties
(define-map access-permissions
  { transcript-id: uint, verifier: principal }
  {
    granted-by: principal,
    granted-at: uint,
    expires-at: uint,
    is-active: bool
  }
)

;; Verification log
(define-map verification-log
  { transcript-id: uint, verification-index: uint }
  {
    verifier: principal,
    verified-at: uint,
    verification-type: (string-ascii 50)
  }
)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-institution-admin (institution-id uint))
  (match (map-get? institutions { institution-id: institution-id })
    institution (is-eq tx-sender (get administrator institution))
    false
  )
)

(define-private (get-institution-by-admin (admin principal))
  (map-get? institution-admins { admin: admin })
)

(define-private (calculate-gpa-points (grade (string-ascii 5)))
  (if (is-eq grade "A+")
    u400
    (if (is-eq grade "A")
      u400
      (if (is-eq grade "A-")
        u370
        (if (is-eq grade "B+")
          u330
          (if (is-eq grade "B")
            u300
            (if (is-eq grade "B-")
              u270
              (if (is-eq grade "C+")
                u230
                (if (is-eq grade "C")
                  u200
                  (if (is-eq grade "C-")
                    u170
                    (if (is-eq grade "D")
                      u100
                      u0
                    )
                  )
                )
              )
            )
          )
        )
      )
    )
  )
)

;; Public Functions

;; Register a new educational institution
(define-public (register-institution
    (name (string-ascii 100))
    (country (string-ascii 50))
    (accreditation-body (string-ascii 100))
    (administrator principal)
  )
  (let
    (
      (new-id (+ (var-get institution-counter) u1))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len country) u0) err-invalid-data)
    
    (map-set institutions
      { institution-id: new-id }
      {
        name: name,
        country: country,
        accreditation-body: accreditation-body,
        administrator: administrator,
        registration-block: stacks-block-height,
        is-active: true,
        total-transcripts-issued: u0,
        reputation-score: u100
      }
    )
    
    (map-set institution-admins
      { admin: administrator }
      { institution-id: new-id }
    )
    
    (var-set institution-counter new-id)
    (ok new-id)
  )
)

;; Update institution status
(define-public (update-institution-status (institution-id uint) (is-active bool))
  (let
    (
      (institution (unwrap! (map-get? institutions { institution-id: institution-id }) err-institution-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set institutions
      { institution-id: institution-id }
      (merge institution { is-active: is-active })
    )
    (ok true)
  )
)

;; Issue a new transcript
(define-public (issue-transcript
    (student principal)
    (degree-type (string-ascii 50))
    (major (string-ascii 100))
    (graduation-date uint)
    (gpa uint)
    (total-credits uint)
  )
  (let
    (
      (admin-record (unwrap! (get-institution-by-admin tx-sender) err-not-institution-admin))
      (institution-id (get institution-id admin-record))
      (institution (unwrap! (map-get? institutions { institution-id: institution-id }) err-institution-not-found))
      (new-transcript-id (+ (var-get transcript-counter) u1))
      (student-count (default-to { count: u0 } (map-get? student-transcript-count { student: student })))
      (new-student-index (+ (get count student-count) u1))
    )
    (asserts! (get is-active institution) err-institution-inactive)
    (asserts! (> (len degree-type) u0) err-invalid-data)
    (asserts! (> (len major) u0) err-invalid-data)
    (asserts! (<= gpa u400) err-invalid-gpa)
    (asserts! (> total-credits u0) err-invalid-credits)
    
    (map-set transcripts
      { transcript-id: new-transcript-id }
      {
        student: student,
        institution-id: institution-id,
        degree-type: degree-type,
        major: major,
        graduation-date: graduation-date,
        gpa: gpa,
        total-credits: total-credits,
        issued-block: stacks-block-height,
        is-revoked: false,
        revocation-reason: none,
        verification-count: u0
      }
    )
    
    (map-set student-transcripts
      { student: student, index: new-student-index }
      { transcript-id: new-transcript-id }
    )
    
    (map-set student-transcript-count
      { student: student }
      { count: new-student-index }
    )
    
    (map-set transcript-course-count
      { transcript-id: new-transcript-id }
      { count: u0 }
    )
    
    (map-set institutions
      { institution-id: institution-id }
      (merge institution { total-transcripts-issued: (+ (get total-transcripts-issued institution) u1) })
    )
    
    (var-set transcript-counter new-transcript-id)
    (ok new-transcript-id)
  )
)

;; Add course record to transcript
(define-public (add-course-record
    (transcript-id uint)
    (course-code (string-ascii 20))
    (course-name (string-ascii 100))
    (credits uint)
    (grade (string-ascii 5))
    (semester (string-ascii 20))
    (year uint)
  )
  (let
    (
      (transcript (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
      (admin-record (unwrap! (get-institution-by-admin tx-sender) err-not-institution-admin))
      (institution-id (get institution-id admin-record))
      (course-count (default-to { count: u0 } (map-get? transcript-course-count { transcript-id: transcript-id })))
      (new-course-index (+ (get count course-count) u1))
    )
    (asserts! (is-eq (get institution-id transcript) institution-id) err-not-authorized)
    (asserts! (not (get is-revoked transcript)) err-transcript-revoked)
    (asserts! (> (len course-code) u0) err-invalid-data)
    (asserts! (> (len course-name) u0) err-invalid-data)
    (asserts! (> credits u0) err-invalid-credits)
    
    (map-set course-records
      { transcript-id: transcript-id, course-index: new-course-index }
      {
        course-code: course-code,
        course-name: course-name,
        credits: credits,
        grade: grade,
        semester: semester,
        year: year
      }
    )
    
    (map-set transcript-course-count
      { transcript-id: transcript-id }
      { count: new-course-index }
    )
    
    (ok new-course-index)
  )
)

;; Revoke a transcript
(define-public (revoke-transcript (transcript-id uint) (reason (string-ascii 200)))
  (let
    (
      (transcript (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
      (admin-record (unwrap! (get-institution-by-admin tx-sender) err-not-institution-admin))
      (institution-id (get institution-id admin-record))
    )
    (asserts! (is-eq (get institution-id transcript) institution-id) err-not-authorized)
    
    (map-set transcripts
      { transcript-id: transcript-id }
      (merge transcript {
        is-revoked: true,
        revocation-reason: (some reason)
      })
    )
    (ok true)
  )
)

;; Grant access to verifier
(define-public (grant-access (transcript-id uint) (verifier principal) (duration uint))
  (let
    (
      (transcript (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
      (student (get student transcript))
    )
    (asserts! (is-eq tx-sender student) err-not-authorized)
    (asserts! (not (get is-revoked transcript)) err-transcript-revoked)
    
    (map-set access-permissions
      { transcript-id: transcript-id, verifier: verifier }
      {
        granted-by: student,
        granted-at: stacks-block-height,
        expires-at: (+ stacks-block-height duration),
        is-active: true
      }
    )
    (ok true)
  )
)

;; Revoke access from verifier
(define-public (revoke-access (transcript-id uint) (verifier principal))
  (let
    (
      (transcript (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
      (student (get student transcript))
      (permission (unwrap! (map-get? access-permissions { transcript-id: transcript-id, verifier: verifier }) err-access-denied))
    )
    (asserts! (is-eq tx-sender student) err-not-authorized)
    
    (map-set access-permissions
      { transcript-id: transcript-id, verifier: verifier }
      (merge permission { is-active: false })
    )
    (ok true)
  )
)

;; Verify transcript authenticity
(define-public (verify-transcript (transcript-id uint))
  (let
    (
      (transcript (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
      (permission (map-get? access-permissions { transcript-id: transcript-id, verifier: tx-sender }))
      (has-permission (match permission
        perm (and (get is-active perm) (>= (get expires-at perm) stacks-block-height))
        false
      ))
      (is-student (is-eq tx-sender (get student transcript)))
      (verification-count (get verification-count transcript))
      (new-verification-index (+ verification-count u1))
    )
    (asserts! (or has-permission is-student) err-access-denied)
    (asserts! (not (get is-revoked transcript)) err-transcript-revoked)
    
    (map-set verification-log
      { transcript-id: transcript-id, verification-index: new-verification-index }
      {
        verifier: tx-sender,
        verified-at: stacks-block-height,
        verification-type: "standard"
      }
    )
    
    (map-set transcripts
      { transcript-id: transcript-id }
      (merge transcript { verification-count: new-verification-index })
    )
    
    (var-set total-verifications (+ (var-get total-verifications) u1))
    (ok transcript)
  )
)

;; Read-only functions

(define-read-only (get-institution (institution-id uint))
  (ok (unwrap! (map-get? institutions { institution-id: institution-id }) err-institution-not-found))
)

(define-read-only (get-transcript (transcript-id uint))
  (ok (unwrap! (map-get? transcripts { transcript-id: transcript-id }) err-transcript-not-found))
)

(define-read-only (get-course-record (transcript-id uint) (course-index uint))
  (ok (unwrap! (map-get? course-records { transcript-id: transcript-id, course-index: course-index }) err-invalid-data))
)

(define-read-only (get-student-transcript-by-index (student principal) (index uint))
  (match (map-get? student-transcripts { student: student, index: index })
    record (ok (get transcript-id record))
    err-transcript-not-found
  )
)

(define-read-only (get-student-transcript-count (student principal))
  (ok (get count (default-to { count: u0 } (map-get? student-transcript-count { student: student }))))
)

(define-read-only (get-transcript-course-count (transcript-id uint))
  (ok (get count (default-to { count: u0 } (map-get? transcript-course-count { transcript-id: transcript-id }))))
)

(define-read-only (check-access (transcript-id uint) (verifier principal))
  (match (map-get? access-permissions { transcript-id: transcript-id, verifier: verifier })
    permission (ok (and (get is-active permission) (>= (get expires-at permission) stacks-block-height)))
    (ok false)
  )
)

(define-read-only (get-institution-counter)
  (ok (var-get institution-counter))
)

(define-read-only (get-transcript-counter)
  (ok (var-get transcript-counter))
)

(define-read-only (get-total-verifications)
  (ok (var-get total-verifications))
)

(define-read-only (get-verification-record (transcript-id uint) (verification-index uint))
  (ok (unwrap! (map-get? verification-log { transcript-id: transcript-id, verification-index: verification-index }) err-invalid-data))
)

(define-read-only (is-transcript-valid (transcript-id uint))
  (match (map-get? transcripts { transcript-id: transcript-id })
    transcript (ok (not (get is-revoked transcript)))
    err-transcript-not-found
  )
)

;; title: transcript-ledger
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

