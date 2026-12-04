# Employee limit enforcement

Employee create and delete operations use authenticated Flutter clients and
direct Firestore transactions. They do not call Firebase Cloud Functions.

## Employee transaction paths

- Employee records: `/employees/{employeeId}`
- Per-shop counter: `/shops/{shopId}/usage_counters/employees`
- Attendance PIN lock: `/shops/{shopId}/employee_identity_keys/pin-{pin}`
- Optional normalized-phone lock:
  `/shops/{shopId}/employee_identity_keys/phone-{phoneNormalized}`

Create writes the employee, identity locks, and incremented counter in one
transaction. Delete removes the employee and any matching locks while
decrementing the same counter in one transaction. The counter serializes
concurrent operations for a shop. Flutter rejects missing or malformed
counters; Firestore Rules also require the existing counter and validate the
exact before/after count and mutation ID. Counter documents must be initialized
through the existing metadata setup/reconciliation process; client creation
and deletion of counter documents are denied.

## Rules-enforced authorization and limits

Firestore Rules derive the caller from `request.auth.uid`, verify the matching
`business_owners/{uid}` profile and its Shop ID, require an active account and
subscription, and read the current plan at
`super_admin_subscription_plans/{planId}`. The configured limit is enforced on
the transaction's proposed count. Basic Plan employee creation is capped at
two, including when its configured value is higher; other plans use their
configured `limits.employees` value. Missing or malformed limits fail closed.

The Flutter-side Owner UID and Shop ID checks provide early feedback only; the
Firestore Rules remain the authorization and concurrency boundary. They also
validate the employee payload, three-digit attendance PIN, lock ownership,
counter mutation, and deletion ownership. Invoices retain their historical
employee name and ID when an employee is deleted.

## Emulator verification

`npm run test:rules` runs the Firestore Rules emulator suite. It includes
successful atomic create/delete transactions, duplicate identity rejection,
cross-shop denial, and a Basic Plan case that allows two employees and denies
the third. These source rules have not been deployed to production. Existing
shops need valid initialized counters before direct creation/deletion can
succeed; do not fabricate counter values or bypass the rules.
