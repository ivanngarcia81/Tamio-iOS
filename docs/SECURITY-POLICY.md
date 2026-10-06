# Tamio · Information Security Policy

**Version 1.0 · Effective October 5, 2026 · Owner: Ivan Garcia, Founder & Lead Developer (ig07644@gmail.com)**
Reviewed at least once a year and whenever the system or its providers change materially.

## 1. Purpose and scope

Tamio is church-administration software (treasury and secretary records) for iPhone, iPad, Mac and
the web. This policy covers the people, systems and providers that store or process Tamio customer
data, including bank data received from Plaid. Its goal is to protect the confidentiality,
integrity and availability of that data and to identify, mitigate and monitor security risks.

## 2. Roles and responsibility

The Founder is responsible for information security: maintaining this policy, granting and revoking
access, reviewing providers, and responding to incidents. Anyone given access in the future must
read and accept this policy first, and gets only the access their work requires.

## 3. Data we handle

- **Church records:** members, contributions, expenses, deposits, minutes and letters.
- **Account data:** user names, email addresses and roles.
- **Bank data (optional, US only, through Plaid):** institution name, account names and last four
  digits, balances and transactions. **Tamio is read-only: it never moves money.** Bank usernames
  and passwords are entered in Plaid Link and are never seen or stored by Tamio.

## 4. Access control and authentication

- **Administrative accounts** (GitHub, Supabase, Plaid, Apple Developer, email) are personal,
  never shared, and protected with strong unique passwords and **multi-factor authentication**,
  stored in a password manager (1Password).
- **Least privilege:** each person gets only the access their work requires. Access is removed the
  same day it is no longer needed, and the list of who has access is reviewed every quarter.
- **In the product:** every church's data is isolated by row-level security in the database. Roles
  (administrator, treasurer, secretary) are enforced on the server, not only in the app. Bank data
  is visible only to administrators and treasurers. Only an administrator can connect or disconnect
  a bank.
- **Plaid access tokens** are kept in a server-side table with no access for app users at all.
  Only server functions running with the service role can read them; no device ever receives one.

## 5. Data protection and encryption

- **In transit:** all traffic between the apps, the server and Plaid uses TLS (HTTPS).
- **At rest:** data is stored in Supabase (PostgreSQL), which encrypts it at rest.
- **Secrets** (Plaid client ID and secret, service keys) live only in the server's secret store,
  never in source code. The code repository is private.
- **On devices:** the app's local database uses iOS file protection, and the app can require
  Face ID / Touch ID to open. Signing out clears the session on that device.

## 6. Secure development and change management

- All code changes go through version control (Git/GitHub) with a written description, and are
  tested before release: automated tests on simulators and devices, and server-side SQL tests for
  permissions and isolation.
- Database changes are made only through reviewed migrations. Permission and isolation rules have
  automated tests that must pass before a migration is applied to production.
- Apps are distributed only through the Apple App Store and a notarized, signed Mac installer.

## 7. Vulnerability and patch management

- Development tools, the operating systems of work devices, and third-party libraries (Supabase,
  Plaid Link, GRDB) are kept up to date. Dependencies are reviewed at least monthly and before
  every release, and security updates are applied promptly.
- Database security advisories from Supabase are reviewed at least monthly and before every release.
- Work devices use full-disk encryption, a screen lock and current OS updates.

## 8. Logging and monitoring

- Changes to financial records are kept in an append-only audit trail that app users cannot edit
  or delete.
- Server function and database logs (Supabase) are reviewed when anomalies are reported and as
  part of each release.

## 9. Incident response

When a security incident is suspected (unauthorized access, a leaked key, data exposure):

1. **Contain:** revoke or rotate the affected credentials and keys (including Plaid secrets and,
   if needed, remove affected Plaid Items) and block the access path.
2. **Assess:** use the logs and the audit trail to determine what data and which churches were
   affected.
3. **Notify:** tell affected customers, Plaid (as its agreement requires) and authorities where
   the law requires, without undue delay.
4. **Fix and review:** fix the root cause, add a test that would have caught it, and update this
   policy if needed.

## 10. Data retention and deletion

- Customer data is kept while the church's account is active.
- An administrator can disconnect a bank at any time. Tamio then calls Plaid `/item/remove` and
  deletes the access token. Transactions already imported stay part of the church's books.
- When a church's last account is deleted, Tamio removes every bank connection in Plaid **before**
  deleting the church's data. If Plaid cannot be reached, nothing is deleted and the deletion can
  be retried.
- Users can request access to or deletion of their data through the contact on tamio.church.

## 11. Third-party providers

Tamio relies on Supabase (database, authentication and server functions), Plaid (bank
connections), Apple (app distribution) and GitHub (source code). Providers are chosen for their
security practices and reviewed at least once a year. Data is shared with them only as needed to
run the service, as described in the privacy policy at tamio.church.
