# Configurable Self Registration/Login for Experience Cloud

<a href="https://githubsfdeploy.herokuapp.com?owner=SalesforceLabs&repo=Configurable-Self-Registration-for-Experience-Cloud">
  <img alt="Deploy to Salesforce" src="https://raw.githubusercontent.com/afawcett/githubsfdeploy/master/src/main/webapp/resources/img/deploy.png">
</a>

Click **Deploy to Salesforce** to log in to your org and push this repository's metadata as unmanaged source. Choose Production / Developer or Sandbox on the deploy page, then confirm. The tool does not run Apex tests, so use a sandbox or Developer Edition; production deployments that include Apex will be blocked.

Alternatively, install the latest released version from the App Exchange listing: https://appexchange.salesforce.com/appxListingDetail?listingId=c06efea1-214d-4dda-b87b-3e7186319593.

Clone this repository if you want to make your own changes and deploy with Salesforce CLI.

User Guide is available under the "docs" folder. See [INSTALLATION_GUIDE.md](docs/INSTALLATION_GUIDE.md)

Release notes for v2.0 are below. Older versions are in [docs/PREVIOUS_RELEASE_NOTES.md](docs/PREVIOUS_RELEASE_NOTES.md). Latest version is v2.0 - Winter 27 Release.

## NOTES:

If deploying from the repository as an unmanaged package, ensure that the user you are running the deployment as has a role assigned to them on their User record otherwise Apex Tests will fail with "portal owner must have a role".

---

# RELEASE CHANGES - v2.0 - Winter 27 Release

If you are installing for the first time, then please follow the installation guide [INSTALLATION_GUIDE.md](docs/INSTALLATION_GUIDE.md). 

For orgs upgrading from a previous version < v2.0, please note that v2.0 includes a breaking setup change for existing sites. Login and self-registration configuration has moved out of Experience Builder and onto Custom Metadata so that sensitive settings are never exposed to the guest user in the browser.

## Deprecated components — you must switch and reconfigure

After install or upgrade, the previous Experience Builder components stay on the page but **do not run**. They only show a deprecation notice. Builder properties on those components are **ignored**. Login and registration will not work until you replace them and copy any customised settings onto Custom Metadata.

| Deprecated component (API name) | Experience Builder label | Replace with (API name) | New Builder label |
| :--- | :--- | :--- | :--- |
| `customLoginCPE` | @deprecated - Custom Login - DO NOT USE THIS COMPONENT | `customLoginCmdt` | **SF Labs: Custom Login** |
| `customSelfRegistrationCPropEditor` | @deprecated - Custom Self Registration - DO NOT USE THIS COMPONENT | `customSelfRegistrationCmdt` | **SF Labs: Custom Self Registration** |
| `customSelfRegistrationCPE` | @deprecated - DO NOT USE THIS COMPONENT | `customSelfRegistrationCmdt` | **SF Labs: Custom Self Registration** |

`customSelfRegistrationCPE` is the older v1.86-era bundle. It is kept in the managed package so upgrades do not break; it is replaced by the same new Self Registration component.

The deprecated bundles cannot be removed from a managed package, so they remain as inert stubs. Their Experience Builder properties are retained only for package compatibility.

**Why this is required:**

1. **The old components are inert.** Leaving them on Login or Register pages means users see a warning instead of a working form. There is no fallback to the previous Builder-driven behaviour.
2. **Builder settings do not carry over.** Labels, error messages, redirects, passwordless options, custom query, access level, create-if-not-found, Account Id, record type, and similar values used to live on the component in Experience Builder. Those values are no longer read. Copy anything you customised onto Custom Metadata **before** you remove the old components.
3. **Configuration is server-side on purpose.** The new components expose **no** Experience Builder properties. Apex loads the full Custom Experience Cloud Setting record. The browser only receives display strings (button labels, waiting messages, password-match error). Custom query, Account Id, profile, and record type are never sent to the guest user.

**Reconfiguration is two steps:**

1. Open the **Configurable Self Registration & Login** app > **Configuration** tab (or edit the **Login Settings** / **Self Registration Settings** Custom Experience Cloud Setting records and field mappings in Setup) to configure your settings.
2. In Experience Builder, remove the deprecated component from the Login and/or Register page, add **SF Labs: Custom Login** or **SF Labs: Custom Self Registration**, and publish. There is nothing to set in the property panel.

If you only install the package and do not swap the components, existing sites keep the deprecated bundles and login/registration stop working. If you swap the components but do not copy settings into Custom Metadata, you get the packaged defaults (including the sample Person Account query on Self Registration Settings), not your previous Builder configuration.

## New Configuration Admin App

v2.1 introduces a dedicated **Configuration** tab inside the **Configurable Self Registration & Login** Lightning app (`cmdtConfigurationAdmin` LWC) so admins can manage all Login and Self Registration Custom Metadata without manually editing records in Setup:

* **Guided settings management** — Configure Site selection, Authentication mode (Password, Passwordless Email, or Passwordless SMS), Buttons & redirect, Logging, Record matching & creation (with Person Account vs Business Account / Contact toggle and Parent Account / Record Type pickers), and Error messages in one place.
* **Per-site configuration & overrides** — Configure shared defaults (`ALL`) or select an individual Experience Cloud site to create site-specific settings and override individual field mappings without affecting other sites.
* **Field mapping editor** — View, create, and edit Login and Self Registration form fields in a modal with collapsible sections for Field configuration, Validation, and Icons & CSS (including an SLDS 2 utility icon picker).
* **Real-time deployment feedback** — Saving deploys Custom Metadata asynchronously and subscribes to the new `Experience_Cloud_CMDT_Deploy__e` Platform Event to refresh automatically when the deployment finishes.
* **Dedicated admin permission set** — Assign **Custom Self Registration & Login Configuration - Internal Access** (`Custom_Experience_Cloud_Configuration_Access`, which includes the `Manage_Experience_Cloud_Auth_Configuration` custom permission) to admins who should have access to the Configuration tab.

![Configuration tab in the Configurable Self Registration & Login app](docs/images/admin-app-overview.png)

## Email Domain Validation (Self Registration)

Self Registration now supports validating email domains during sign-up:

* **Global Apex interface (`EmailDomainValidator`)** — Implement `isEmailAccepted(String emailAddress)` in a custom Apex class to enforce custom domain rules, or use the packaged **`BlockedEmailDomainValidator`** class.
* **Configurable blocklist** — Set **Email Domain Validator Class** and **Blocked Email Domains** (line- or comma-separated domains; subdomains are also blocked) on Self Registration Settings or in the Configuration app.
* **Per-field validation message** — Enable **Validate Email Domain** and set **Email Domain Validation Message** on any Custom Registration Configuration field mapping to control which field(s) are checked and what message is shown on rejection.

## Custom Experience Cloud Setting records

| Record label | Developer name | Type | Portal Name | Used by |
| :--- | :--- | :--- | :--- | :--- |
| Login Logging | `Login_Logging` | Login | `ALL` | SF Labs: Custom Login |
| Self Registration Logging | `Self_Registration_Logging` | Self Registration | `ALL` | SF Labs: Custom Self Registration |

Apex loads the record whose Type matches and whose **Portal Name** is the current site's Site API Name. Sites without their own record use the `ALL` record, so the packaged settings work until you configure a site of your own in the configuration app. Form fields continue to be defined on **Custom Login Configuration** and **Custom Registration Configuration**.

## Logging outcomes and dashboard

Experience Cloud Log and Experience Cloud Event now include an **Outcome** picklist so reports can show *why* a login or registration succeeded or failed, not only Error vs Information.

Outcome values include: Login Success, Login Failed, Registration Success, Username Exists, Username Not Found, Invalid Password, User Frozen, Password Lockout, Password Validation Failed, Record Create Failed, User Create Failed, Query Error, Configuration Error, No Record Found, Multiple Records Found, Verification Sent, Verification Send Failed, Verification Failed, Verification Success, Email Domain Rejected.

The **Experience Cloud Logging** dashboard has been rebuilt around this field. New reports (mostly last 30 days):

**Dashboard widgets**

* Successful Logins / Failed Logins / Successful Self-Reg / Failed Self-Reg (metric tiles)
* Error vs Information by Day (stacked column)
* Errors by Component (donut)
* Outcomes (Last 30 Days) (bar chart by outcome)
* Login Mix (Last 30 Days) (donut of Error vs Information for Login)
* Repeat Login Failures (top users with a User Id on Login errors)
* Recent Errors (table of the 10 newest Error logs, last 7 days)

**Reports in the folder, not on the dashboard**

* Self-Reg Outcomes (Last 30 Days)
* Logs by Type & Component (Last 30 Days)
* Missing Related Records (Last 30 Days) — logs with no User, Account, or Contact

Enable Logging is the **Enable Logging** checkbox on the Login Logging and Self Registration Logging records, which now also hold the rest of the component configuration.

## Other changes

* After login (and after registration login), a safe Experience Cloud `startURL` query parameter is honoured when it is a relative path or stays on the same site. Otherwise the **Portal Redirect** value on the settings record is used.
* Field icons that toggle the input type (for example password show/hide on Login and Self Registration) are keyboard accessible. They render as `lightning-button-icon`, so Tab can focus them and Enter or Space activates them. Screen readers announce an action such as **Show Password** / **Hide Password**. Decorative icons (no toggle icon or type change) stay as non-focusable `lightning-icon`.
* Permission sets have been updated for v2.0: `Custom_Login_Guest_Access` has been removed, and the remaining guest, internal, and configuration admin permission sets have been aligned with the current Apex classes, fields, and custom permissions.
* The installation and setup guide is now in the repository at `docs/INSTALLATION_GUIDE.md` with updated Configuration app screenshots.
