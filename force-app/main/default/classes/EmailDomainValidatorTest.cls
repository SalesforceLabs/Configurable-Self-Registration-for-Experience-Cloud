@isTest
private class EmailDomainValidatorTest {

    private class RejectingValidator implements EmailDomainValidator {
        public Boolean isEmailAccepted(String emailAddress) {
            return false;
        }
    }

    private class AcceptingValidator implements EmailDomainValidator {
        public Boolean isEmailAccepted(String emailAddress) {
            return String.isNotBlank(emailAddress);
        }
    }

    private class ThrowingValidator implements EmailDomainValidator {
        public Boolean isEmailAccepted(String emailAddress) {
            throw new EmailDomainValidatorException('Validator failed');
        }
    }

    private class EmailDomainValidatorException extends Exception {}

    /**
     * @description Builds a Self Registration mapping for the tests. Validate Email Domain is set on the mapping, as it is in the org.
     */
    private static SiteUtilities.CustomConfigurationWrapper mapping(String fieldName, String emailDomainValidationMessage, Boolean validateEmailDomain) {
        SiteUtilities.CustomConfigurationWrapper wrapper = new SiteUtilities.CustomConfigurationWrapper(
            'email', fieldName, fieldName, null, null, null, false, null, null, null
        );
        wrapper.validateEmailDomain = validateEmailDomain;
        wrapper.emailDomainValidationMessage = emailDomainValidationMessage;
        return wrapper;
    }

    @isTest
    static void freeEmailDomainsAreRejected() {
        BlockedEmailDomainValidator.blockedDomainsOverride = 'gmail.com, @hotmail.co.uk\nyahoo.com; outlook.com.';
        BlockedEmailDomainValidator validator = new BlockedEmailDomainValidator();

        System.assertEquals(false, validator.isEmailAccepted('person@gmail.com'), 'gmail.com should be rejected');
        System.assertEquals(false, validator.isEmailAccepted('Person@Hotmail.co.uk'), 'Domain matching should ignore case');
        System.assertEquals(false, validator.isEmailAccepted('person@yahoo.com'), 'yahoo.com should be rejected');
        System.assertEquals(false, validator.isEmailAccepted('person@mail.outlook.com'), 'A subdomain of a free domain should be rejected');
        System.assertEquals(true, validator.isEmailAccepted('person@acme.example'), 'A company domain should be accepted');
        System.assertEquals(true, validator.isEmailAccepted('not-an-email'), 'A value with no domain should be left to the email field format check');
        System.assertEquals(true, validator.isEmailAccepted(null), 'A blank address should be left to the required-field check');

        BlockedEmailDomainValidator.blockedDomainsOverride = '';
        System.assertEquals(true, new BlockedEmailDomainValidator().isEmailAccepted('person@gmail.com'), 'An empty domain list should not reject an address');
        System.assertEquals(true, BlockedEmailDomainValidator.usesConfigurableDomainList('ns.BlockedEmailDomainValidator'), 'A namespaced packaged class should use the configurable list');
        System.assertEquals(false, BlockedEmailDomainValidator.usesConfigurableDomainList('SomeOtherValidator'), 'Another class should not require the domain list');
        BlockedEmailDomainValidator.blockedDomainsOverride = null;
    }

    @isTest
    static void blockedDomainsComeFromTheSitesSettings() {
        SiteUtilities.mockComponentSettings = new Map<String, Object>{ 'blockedEmailDomains' => 'gmail.com' };
        System.assertEquals(false, new BlockedEmailDomainValidator().isEmailAccepted('person@gmail.com'), 'The list on the settings record the site uses should apply');

        SiteUtilities.mockComponentSettings = new Map<String, Object>{ 'blockedEmailDomains' => null };
        System.assertEquals(true, new BlockedEmailDomainValidator().isEmailAccepted('person@gmail.com'), 'A blank list on the site record should not fall back to the ALL list');
        SiteUtilities.mockComponentSettings = null;
    }

    @isTest
    static void blankClassDoesNothing() {
        System.assertEquals(
            null,
            SiteUtilities.emailDomainRejectionMessage(
                new Map<String, Object>{'Email' => 'person@gmail.com'},
                new Map<String, Object>()
            ),
            'No validator class should leave the email address alone'
        );
    }

    @isTest
    static void rejectionUsesTheMappingRegexMessage() {
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Use your work email address.', true)
        };
        SiteUtilities.mockEmailDomainValidator = new RejectingValidator();

        String message = SiteUtilities.emailDomainRejectionMessage(
            new Map<String, Object>{'Email' => 'person@gmail.com'},
            new Map<String, Object>{'emailDomainValidatorClass' => 'RejectingValidator'}
        );

        System.assertEquals('Use your work email address.', message, 'A false result should return the Regex Message of the flagged mapping');
        SiteUtilities.mockEmailDomainValidator = null;
        SiteUtilities.mockMetadataList = null;
    }

    @isTest
    static void flaggedMappingWithoutMessageUsesTheFallback() {
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', null, true)
        };
        SiteUtilities.mockEmailDomainValidator = new RejectingValidator();

        String message = SiteUtilities.emailDomainRejectionMessage(
            new Map<String, Object>{'Email' => 'person@gmail.com'},
            new Map<String, Object>{'emailDomainValidatorClass' => 'RejectingValidator'}
        );

        System.assertEquals(SiteUtilities.EMAIL_DOMAIN_FALLBACK_MESSAGE, message, 'A mapping with no Regex Message should use the fallback message');
        SiteUtilities.mockEmailDomainValidator = null;
        SiteUtilities.mockMetadataList = null;
    }

    @isTest
    static void acceptedAddressDoesNothing() {
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('PersonEmail', 'Use your work email address.', true)
        };
        SiteUtilities.mockEmailDomainValidator = new AcceptingValidator();

        System.assertEquals(
            null,
            SiteUtilities.emailDomainRejectionMessage(
                new Map<String, Object>{'PersonEmail' => 'person@acme.example'},
                new Map<String, Object>{'emailDomainValidatorClass' => 'AcceptingValidator'}
            ),
            'A true result should not return a message'
        );
        SiteUtilities.mockEmailDomainValidator = null;
        SiteUtilities.mockMetadataList = null;
    }

    @isTest
    static void everyFlaggedFieldIsChecked() {
        BlockedEmailDomainValidator.blockedDomainsOverride = 'yahoo.com';
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Email message', true),
            mapping('PersonEmail', 'Use your work email address.', true)
        };

        String message = SiteUtilities.emailDomainRejectionMessage(
            new Map<String, Object>{
                'Email' => 'person@acme.example',
                'PersonEmail' => 'person@yahoo.com'
            },
            new Map<String, Object>{'emailDomainValidatorClass' => 'BlockedEmailDomainValidator'}
        );

        System.assertEquals('Use your work email address.', message, 'PersonEmail should be checked as well as Email, and return its own message');
        SiteUtilities.mockMetadataList = null;
        BlockedEmailDomainValidator.blockedDomainsOverride = null;
    }

    @isTest
    static void onlyMappingsWithValidateEmailDomainAreChecked() {
        BlockedEmailDomainValidator.blockedDomainsOverride = 'gmail.com';
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Work_Email__c', 'Use your work email address.', true),
            mapping('Personal_Email__c', 'Personal message', false)
        };
        Map<String, Object> settings = new Map<String, Object>{'emailDomainValidatorClass' => 'BlockedEmailDomainValidator'};

        System.assertEquals(
            'Use your work email address.',
            SiteUtilities.emailDomainRejectionMessage(new Map<String, Object>{'Work_Email__c' => 'person@gmail.com'}, settings),
            'A custom field with Validate Email Domain ticked should be checked'
        );
        System.assertEquals(
            null,
            SiteUtilities.emailDomainRejectionMessage(new Map<String, Object>{'Personal_Email__c' => 'person@gmail.com'}, settings),
            'A field without Validate Email Domain should not be checked'
        );
        System.assertEquals(
            null,
            SiteUtilities.emailDomainRejectionMessage(new Map<String, Object>{'Email' => 'person@gmail.com'}, settings),
            'A field with no mapping should not be checked, even when it is named Email'
        );

        SiteUtilities.mockMetadataList = null;
        BlockedEmailDomainValidator.blockedDomainsOverride = null;
    }

    @isTest
    static void missingOrInvalidClassIsAConfigurationError() {
        System.assertEquals(
            SiteUtilities.EMAIL_DOMAIN_VALIDATOR_ERROR,
            SiteUtilities.validateEmailDomainValidatorClass('NotARealClassName'),
            'A missing class should be reported when settings are saved or the form loads'
        );
        System.assertEquals(
            SiteUtilities.EMAIL_DOMAIN_VALIDATOR_ERROR,
            SiteUtilities.validateEmailDomainValidatorClass('SiteUtilities'),
            'A class that does not implement EmailDomainValidator should be rejected'
        );
        System.assertEquals(null, SiteUtilities.validateEmailDomainValidatorClass('BlockedEmailDomainValidator'), 'The packaged validator should be accepted');
        System.assertEquals(null, SiteUtilities.validateEmailDomainValidatorClass(null), 'A blank class name should skip the check');

        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Use your work email address.', true)
        };
        try {
            SiteUtilities.emailDomainRejectionMessage(
                new Map<String, Object>{'Email' => 'person@acme.example'},
                new Map<String, Object>{'emailDomainValidatorClass' => 'NotARealClassName'}
            );
            System.assert(false, 'Registration should not continue when the validator class cannot be created');
        }
        catch (SiteUtilities.ComponentSettingsException ex) {
            System.assertEquals(SiteUtilities.EMAIL_DOMAIN_VALIDATOR_ERROR, ex.getMessage(), 'The guest should see the configuration error');
        }
        finally {
            SiteUtilities.mockMetadataList = null;
        }
    }

    @isTest
    static void validatorExceptionIsAConfigurationError() {
        SiteUtilities.mockEmailDomainValidator = new ThrowingValidator();
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Use your work email address.', true)
        };
        SiteUtilities.messages.clear();

        try {
            SiteUtilities.emailDomainRejectionMessage(
                new Map<String, Object>{'Email' => 'person@acme.example'},
                new Map<String, Object>{'emailDomainValidatorClass' => 'ThrowingValidator'}
            );
            System.assert(false, 'An exception from the validator should stop registration');
        }
        catch (SiteUtilities.ComponentSettingsException ex) {
            System.assertEquals(SiteUtilities.EMAIL_DOMAIN_VALIDATOR_ERROR, ex.getMessage(), 'The validator failure should be reported as a configuration error');
            System.assert(SiteUtilities.messages[0].contains('Validator failed'), 'The underlying exception should be kept for the log');
        }
        finally {
            SiteUtilities.mockEmailDomainValidator = null;
            SiteUtilities.mockMetadataList = null;
            SiteUtilities.messages.clear();
        }
    }

    @isTest
    static void checkEmailDomainReturnsTheMappingMessage() {
        BlockedEmailDomainValidator.blockedDomainsOverride = 'gmail.com';
        SiteUtilities.mockComponentSettings = new Map<String, Object>{
            'emailDomainValidatorClass' => 'BlockedEmailDomainValidator'
        };
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Use your work email address.', true),
            mapping('PersonEmail', 'Personal message', false)
        };

        System.assertEquals(
            'Use your work email address.',
            SiteRegistrationController.checkEmailDomain('person@gmail.com', 'Email'),
            'The form should receive the Regex Message of the flagged mapping for a rejected domain'
        );
        System.assertEquals(
            null,
            SiteRegistrationController.checkEmailDomain('person@acme.example', 'Email'),
            'An accepted domain should return no message'
        );
        System.assertEquals(
            null,
            SiteRegistrationController.checkEmailDomain('person@gmail.com', 'PersonEmail'),
            'A field without Validate Email Domain should not be checked'
        );
        System.assertEquals(
            null,
            SiteRegistrationController.checkEmailDomain('person@gmail.com', null),
            'A missing field name should return no message'
        );

        SiteUtilities.mockComponentSettings = new Map<String, Object>();
        System.assertEquals(
            null,
            SiteRegistrationController.checkEmailDomain('person@gmail.com', 'Email'),
            'No configured class should return no message'
        );

        SiteUtilities.mockComponentSettings = null;
        SiteUtilities.mockMetadataList = null;
        BlockedEmailDomainValidator.blockedDomainsOverride = null;
    }

    @isTest
    static void registerUserStopsBeforeCreatingAUser() {
        BlockedEmailDomainValidator.blockedDomainsOverride = 'gmail.com';
        SiteUtilities.mockComponentSettings = new Map<String, Object>{
            'loggingEnabled' => true,
            'emailDomainValidatorClass' => 'BlockedEmailDomainValidator'
        };
        SiteUtilities.mockMetadataList = new List<SiteUtilities.CustomConfigurationWrapper>{
            mapping('Email', 'Use your work email address.', true)
        };
        SiteUtilities.messages.clear();

        try {
            SiteRegistrationController.registerUser('{"Email":"person@gmail.com","FirstName":"Pat","LastName":"Lee"}', null);
            System.assert(false, 'A rejected email domain should stop registration');
        }
        catch (AuraHandledException ex) {
            Boolean found = false;
            for (String message : SiteUtilities.messages) {
                if (message.contains('rejected by the email domain validator')) {
                    found = true;
                }
            }
            System.assertEquals(true, found, 'The rejection should be written to the registration log');
        }
        finally {
            SiteUtilities.mockComponentSettings = null;
            SiteUtilities.mockMetadataList = null;
            SiteUtilities.messages.clear();
            BlockedEmailDomainValidator.blockedDomainsOverride = null;
        }
    }

    @isTest
    static void displaySettingsExposeOnlyWhetherTheCheckIsEnabled() {
        SiteUtilities.mockComponentSettings = new Map<String, Object>{
            'buttonLabel' => 'Sign Up',
            'buttonWaitingMessage' => 'Registering... Please Wait.',
            'buttonAwaitingCodeMessage' => 'Submit Verification Code',
            'passwordMatchError' => 'Passwords do not match',
            'emailDomainValidatorClass' => 'BlockedEmailDomainValidator',
            'blockedEmailDomains' => 'gmail.com',
            'customQuery' => 'SELECT Id FROM Contact'
        };

        Map<String, Object> selfRegistration = (Map<String, Object>) JSON.deserializeUntyped(
            SiteUtilities.getDisplaySettings(SiteUtilities.SELF_REG_COMPONENT_NAME)
        );
        System.assertEquals(true, selfRegistration.get('emailDomainCheckEnabled'), 'The form needs to know that a validator is configured');
        System.assertEquals(false, selfRegistration.containsKey('emailDomainValidatorClass'), 'The class name must stay server side');
        System.assertEquals(false, selfRegistration.containsKey('blockedEmailDomains'), 'The blocked domain list must stay server side');
        System.assertEquals(false, selfRegistration.containsKey('customQuery'), 'The custom query must stay server side');

        Map<String, Object> login = (Map<String, Object>) JSON.deserializeUntyped(
            SiteUtilities.getDisplaySettings(SiteUtilities.LOGIN_COMPONENT_NAME)
        );
        System.assertEquals(false, login.containsKey('emailDomainCheckEnabled'), 'Login does not run the email domain check');
        System.assertEquals(5, login.size(), 'Login display settings should be the labels, the password match message and the site base URL');

        SiteUtilities.mockComponentSettings = null;
    }

    @isTest
    static void selfRegistrationSettingsRejectAnInvalidClass() {
        String error = SiteUtilities.validateSelfRegistrationSettings(new Map<String, Object>{
            'customQuery' => 'SELECT Id FROM Contact WHERE Email = :Email LIMIT 1',
            'objectToQuery' => 'Contact',
            'createNotFound' => false,
            'emailDomainValidatorClass' => 'NotARealClassName'
        });
        System.assertEquals(SiteUtilities.EMAIL_DOMAIN_VALIDATOR_ERROR, error, 'An invalid class should block the registration form');

        String missingDomains = SiteUtilities.validateSelfRegistrationSettings(new Map<String, Object>{
            'customQuery' => 'SELECT Id FROM Contact WHERE Email = :Email LIMIT 1',
            'objectToQuery' => 'Contact',
            'createNotFound' => false,
            'emailDomainValidatorClass' => 'BlockedEmailDomainValidator'
        });
        System.assertEquals(BlockedEmailDomainValidator.BLOCKED_DOMAINS_REQUIRED, missingDomains, 'The packaged validator needs a domain list');

        String valid = SiteUtilities.validateSelfRegistrationSettings(new Map<String, Object>{
            'customQuery' => 'SELECT Id FROM Contact WHERE Email = :Email LIMIT 1',
            'objectToQuery' => 'Contact',
            'createNotFound' => false,
            'emailDomainValidatorClass' => 'BlockedEmailDomainValidator',
            'blockedEmailDomains' => 'gmail.com'
        });
        System.assertEquals(null, valid, 'A valid class and domain list should not add a configuration error');
    }
}
