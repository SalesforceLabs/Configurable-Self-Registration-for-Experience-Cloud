/**
 * @description Implemented by an Apex class named on Self Registration Settings (Email Domain Validator Class).
 * Registration calls isEmailAccepted with the submitted email address.
 * Return true to accept the address. Return false to reject it and show the Regex Message
 * configured on that Email field in Custom Registration Configuration.
 * Global so a subscriber org can implement it after this project is installed as a managed package.
 */
global interface EmailDomainValidator {
    Boolean isEmailAccepted(String emailAddress);
}
