/**
 * @description Rejects email addresses whose domain is listed in Blocked Email Domains on Self Registration Settings.
 * Enter BlockedEmailDomainValidator in Email Domain Validator Class, then edit the domain list in the configuration utility.
 * The site Guest User must be granted access to this class.
 */
public with sharing class BlockedEmailDomainValidator implements EmailDomainValidator {

    public static final String BLOCKED_DOMAINS_REQUIRED = 'Add at least one domain to Blocked Email Domains when Email Domain Validator Class is BlockedEmailDomainValidator.';

    // When set, tests use this list instead of the Self Registration Settings record.
    @TestVisible
    private static String blockedDomainsOverride;

    public Boolean isEmailAccepted(String emailAddress) {
        String domain = domainOf(emailAddress);
        if (String.isBlank(domain)) {
            return true;
        }

        for (String blockedDomain : blockedDomains()) {
            if (domain == blockedDomain || domain.endsWith('.' + blockedDomain)) {
                return false;
            }
        }
        return true;
    }

    /**
     * @description True when the named class is this packaged validator, including a namespace prefix.
     */
    public static Boolean usesConfigurableDomainList(String className) {
        if (String.isBlank(className)) {
            return false;
        }
        String name = className.trim();
        Integer separator = name.lastIndexOf('.');
        if (separator >= 0) {
            name = name.substring(separator + 1);
        }
        return name.equalsIgnoreCase('BlockedEmailDomainValidator');
    }

    public static Set<String> parseDomains(String rawDomains) {
        Set<String> domains = new Set<String>();
        if (String.isBlank(rawDomains)) {
            return domains;
        }

        for (String token : rawDomains.toLowerCase().split('[\\s,;]+')) {
            String domain = token.trim();
            if (domain.startsWith('@')) {
                domain = domain.substring(1);
            }
            while (domain.endsWith('.')) {
                domain = domain.removeEnd('.');
            }
            if (String.isNotBlank(domain)) {
                domains.add(domain);
            }
        }
        return domains;
    }

    private static Set<String> blockedDomains() {
        return parseDomains(blockedDomainsOverride != null ? blockedDomainsOverride : configuredDomains());
    }

    //Uses the same settings record as the rest of the form, so a site's own record replaces the ALL list even when it is blank.
    private static String configuredDomains() {
        return SiteUtilities.convertToString(SiteUtilities.getComponentSettings(SiteUtilities.SELF_REG_COMPONENT_NAME).get('blockedEmailDomains'));
    }

    private static String domainOf(String emailAddress) {
        if (String.isBlank(emailAddress) || !emailAddress.contains('@')) {
            return null;
        }

        String domain = emailAddress.trim().substringAfterLast('@').toLowerCase();
        while (domain.endsWith('.')) {
            domain = domain.removeEnd('.');
        }
        return domain;
    }
}
