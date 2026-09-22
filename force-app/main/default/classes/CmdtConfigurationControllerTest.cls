/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Tests for CmdtConfigurationController and CmdtMetadataDeployCallback.
 *****************************************************************************************************/
@isTest
private class CmdtConfigurationControllerTest {

    private static Boolean isPersonAccountEnabled() {
        return Schema.sObjectType.Account.fields.getMap().containsKey('IsPersonAccount');
    }

    @isTest
    static void getAdminContextReturnsPicklistsAndFlags() {
        Test.startTest();
        Map<String, Object> context = CmdtConfigurationController.getAdminContext();
        Test.stopTest();

        System.assert(context.containsKey('fieldTypes'), 'Field types should be returned');
        System.assert(context.containsKey('fieldLabelVariants'), 'Label variants should be returned');
        System.assert(context.containsKey('portalApiNames'), 'Portal API names should be returned');
        System.assert(context.containsKey('sites'), 'Sites should be returned for the experience picker');
        List<Object> sites = (List<Object>) context.get('sites');
        Set<String> networkIds = new Set<String>();
        for (Object siteObj : sites) {
            Map<String, Object> siteOption = (Map<String, Object>) siteObj;
            String networkId = (String) siteOption.get('networkId');
            if (String.isNotBlank(networkId)) {
                System.assert(!networkIds.contains(networkId), 'Each Experience Cloud site should appear once');
                networkIds.add(networkId);
            }
        }
        System.assert(context.containsKey('smsLicensed'), 'SMS licence flag should be returned');
        System.assertEquals(isPersonAccountEnabled(), (Boolean) context.get('personAccountsEnabled'), 'Person Account flag should match the org');

        List<Object> portalApiNames = (List<Object>) context.get('portalApiNames');
        System.assert(!portalApiNames.isEmpty(), 'ALL should always be present as a portal API name option');
        Map<String, Object> firstOption = (Map<String, Object>) portalApiNames[0];
        System.assertEquals('ALL', firstOption.get('value'), 'The first portal API name option should be ALL');
        System.assertEquals(SiteUtilities.checkSMSLicence() > 0, (Boolean) context.get('smsLicensed'), 'SMS licence flag should match the org entitlement');
    }

    @isTest
    static void getConfigurationReturnsLoginSettingsAndMappings() {
        Test.startTest();
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME);
        Test.stopTest();

        System.assertEquals(CmdtConfigurationController.LOGIN_COMPONENT_NAME, configuration.get('componentType'), 'Login should be returned');
        Map<String, Object> settings = (Map<String, Object>) configuration.get('settings');
        System.assertEquals(true, settings.get('exists'), 'Packaged Login Settings record should exist');
        System.assertEquals(CmdtConfigurationController.LOGIN_COMPONENT_NAME, settings.get('type'), 'Type should be Login');
        System.assert(configuration.containsKey('authenticationMode'), 'Authentication mode should be derived');

        List<Object> mappings = (List<Object>) configuration.get('mappings');
        System.assert(mappings.size() > 0, 'Login field mappings should be returned');
        Map<String, Object> firstMapping = (Map<String, Object>) mappings[0];
        System.assert(firstMapping.containsKey('developerName'), 'Mappings should include Developer Name');
        System.assert(firstMapping.containsKey('fieldName'), 'Mappings should include Field API Name');
        System.assert(firstMapping.containsKey('modeCategory'), 'Mappings should include a mode category');
        System.assert(firstMapping.containsKey('personAccountField'), 'Mappings should flag Person Account fields');
    }

    @isTest
    static void getConfigurationReturnsSelfRegistrationSettings() {
        Test.startTest();
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        Test.stopTest();

        Map<String, Object> settings = (Map<String, Object>) configuration.get('settings');
        System.assertEquals(true, settings.get('exists'), 'Packaged Self Registration Settings record should exist');
        System.assertEquals(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, settings.get('type'), 'Type should be Self Registration');
        List<Object> mappings = (List<Object>) configuration.get('mappings');
        System.assert(mappings.size() > 0, 'Self Registration field mappings should be returned');
    }

    @isTest
    static void getConfigurationRejectsUnknownComponentType() {
        try {
            CmdtConfigurationController.getConfiguration('Unknown');
            System.assert(false, 'An unknown component type should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().contains('Login or Self Registration') || ex.getMessage().length() > 0, 'A handled exception should be thrown');
        }
    }

    @isTest
    static void saveComponentSettingsQueuesLoginMetadata() {
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME);
        Map<String, Object> settings = (Map<String, Object>) configuration.get('settings');
        settings.put('buttonLabel', 'Sign In Now');
        settings.put('loggingEnabled', true);

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveComponentSettings(
            CmdtConfigurationController.LOGIN_COMPONENT_NAME,
            JSON.serialize(settings)
        );
        Test.stopTest();

        System.assertEquals(CmdtConfigurationController.mockDeploymentId, result.jobId, 'A mock deployment Id should be returned in tests');
        System.assertEquals(1, result.recordCount, 'A single settings record should be deployed');
        System.assertEquals(1, CmdtConfigurationController.lastDeployedRecords.size(), 'The deployed payload should be captured');
        System.assertEquals(
            CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + settings.get('developerName'),
            CmdtConfigurationController.lastDeployedRecords[0].fullName,
            'The Login Settings record should be targeted'
        );
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Button_Label__c', 'Sign In Now'), 'The button label should be deployed');
    }

    @isTest
    static void saveMappingCreatesNewRegistrationField() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Terms_Accepted',
            'masterLabel' => 'Terms Accepted',
            'active' => true,
            'portalApiName' => 'ALL',
            'displayOrder' => 20,
            'fieldType' => 'checkbox',
            'fieldName' => 'Terms_Accepted__c',
            'fieldLabel' => 'I accept the terms',
            'fieldRequired' => true,
            'fieldRequiredMessage' => 'Please accept the terms',
            'fieldAllowAutoComplete' => false,
            'fieldShowIcon' => false
        };

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveMapping(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
            JSON.serialize(mapping)
        );
        Test.stopTest();

        System.assertEquals(1, result.recordCount, 'A single mapping record should be deployed');
        System.assertEquals(
            CmdtConfigurationController.REGISTRATION_MAPPING_TYPE + '.Terms_Accepted',
            CmdtConfigurationController.lastDeployedRecords[0].fullName,
            'The new registration mapping should use the supplied Developer Name'
        );
        System.assertEquals('Terms Accepted', CmdtConfigurationController.lastDeployedRecords[0].label, 'The mapping label should be deployed');
    }

    @isTest
    static void saveMappingRejectsInvalidDeveloperName() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => '1Invalid',
            'masterLabel' => 'Invalid',
            'portalApiName' => 'ALL',
            'displayOrder' => 1,
            'fieldType' => 'text',
            'fieldName' => 'Custom_Field__c',
            'fieldLabel' => 'Custom Field'
        };

        try {
            CmdtConfigurationController.saveMapping(CmdtConfigurationController.LOGIN_COMPONENT_NAME, JSON.serialize(mapping));
            System.assert(false, 'An invalid Developer Name should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown for an invalid Developer Name');
        }
    }

    @isTest
    static void saveMappingRequiresRequiredMessage() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Custom_Email',
            'masterLabel' => 'Custom Email',
            'portalApiName' => 'ALL',
            'displayOrder' => 1,
            'fieldType' => 'email',
            'fieldName' => 'Email',
            'fieldLabel' => 'Email',
            'fieldRequired' => true
        };

        try {
            CmdtConfigurationController.saveMapping(CmdtConfigurationController.LOGIN_COMPONENT_NAME, JSON.serialize(mapping));
            System.assert(false, 'A required field without a required message should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the required message is missing');
        }
    }

    @isTest
    static void switchAuthenticationModeToPasswordUpdatesLoginSettings() {
        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.switchAuthenticationMode(
            CmdtConfigurationController.LOGIN_COMPONENT_NAME,
            CmdtConfigurationController.MODE_PASSWORD,
            null
        );
        Test.stopTest();

        System.assert(result.recordCount >= 1, 'At least the settings record should be deployed');
        System.assertNotEquals(null, CmdtConfigurationController.lastDeployedRecords, 'Deployed records should be captured');
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Enable_Passwordless_Login__c', false), 'Password mode should disable passwordless login');
    }

    @isTest
    static void switchAuthenticationModeToPasswordlessEmailUpdatesLoginMappings() {
        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.switchAuthenticationMode(
            CmdtConfigurationController.LOGIN_COMPONENT_NAME,
            CmdtConfigurationController.MODE_PASSWORDLESS_EMAIL,
            null
        );
        Test.stopTest();

        System.assert(result.recordCount >= 1, 'Settings and mapping records should be deployed');
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Enable_Passwordless_Login__c', true), 'Passwordless mode should enable passwordless login');
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Passwordless_Method__c', 'Email'), 'Passwordless Email should set the method to Email');

        Boolean passwordDeactivated = false;
        Boolean identifierActivated = false;
        for (Metadata.CustomMetadata record : CmdtConfigurationController.lastDeployedRecords) {
            if (record.fullName.endsWith('.Password')) {
                passwordDeactivated = containsField(record, 'Active__c', false);
            }
            if (record.fullName.endsWith('.Identifier')) {
                identifierActivated = containsField(record, 'Active__c', true);
            }
        }
        System.assertEquals(true, passwordDeactivated, 'The Password mapping should be deactivated for passwordless email');
        System.assertEquals(true, identifierActivated, 'The Identifier mapping should be activated for passwordless email');
    }

    @isTest
    static void saveMappingGeneratesDeveloperNameFromFieldName() {
        Map<String, Object> mapping = new Map<String, Object>{
            'masterLabel' => 'Newsletter Opt In',
            'active' => true,
            'portalApiName' => 'ALL',
            'displayOrder' => 21,
            'fieldType' => 'checkbox',
            'fieldName' => 'Newsletter_Opt_In__c',
            'fieldLabel' => 'Subscribe to our newsletter',
            'fieldRequired' => false,
            'fieldAllowAutoComplete' => false,
            'fieldShowIcon' => false
        };

        Test.startTest();
        CmdtConfigurationController.saveMapping(CmdtConfigurationController.LOGIN_COMPONENT_NAME, JSON.serialize(mapping));
        Test.stopTest();

        System.assertEquals(
            CmdtConfigurationController.LOGIN_MAPPING_TYPE + '.Newsletter_Opt_In_c',
            CmdtConfigurationController.lastDeployedRecords[0].fullName,
            'Developer Name should be generated from the Field API Name when it is not supplied'
        );
    }

    @isTest
    static void switchSelfRegistrationPasswordlessRequiresProfile() {
        try {
            CmdtConfigurationController.switchAuthenticationMode(
                CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
                CmdtConfigurationController.MODE_PASSWORDLESS_EMAIL,
                null
            );
            System.assert(false, 'Passwordless Self Registration should require a profile');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the passwordless profile is missing');
        }
    }

    @isTest
    static void switchAuthenticationModeRejectsUnknownMode() {
        try {
            CmdtConfigurationController.switchAuthenticationMode(CmdtConfigurationController.LOGIN_COMPONENT_NAME, 'magic-link', null);
            System.assert(false, 'An unknown mode should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown for an unknown mode');
        }
    }

    @isTest
    static void switchAuthenticationModeToSmsRequiresLicence() {
        Boolean licensed = SiteUtilities.checkSMSLicence() > 0;

        Test.startTest();
        if (!licensed) {
            try {
                CmdtConfigurationController.switchAuthenticationMode(
                    CmdtConfigurationController.LOGIN_COMPONENT_NAME,
                    CmdtConfigurationController.MODE_PASSWORDLESS_SMS,
                    null
                );
                System.assert(false, 'Passwordless SMS should be rejected when the Identity Verification Credits licence is missing');
            }
            catch (AuraHandledException ex) {
                System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the SMS licence is missing');
            }
        }
        else {
            CmdtConfigurationController.DeployResult result = CmdtConfigurationController.switchAuthenticationMode(
                CmdtConfigurationController.LOGIN_COMPONENT_NAME,
                CmdtConfigurationController.MODE_PASSWORDLESS_SMS,
                null
            );
            System.assert(result.recordCount >= 1, 'Settings and mapping records should be deployed');
            System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Passwordless_Method__c', 'SMS'), 'Passwordless SMS should set the method to SMS');
        }
        Test.stopTest();
    }

    @isTest
    static void switchAuthenticationModeSavesPasswordlessMessages() {
        String optionsJson = JSON.serialize(new Map<String, Object>{
            'failedCodeVerificationMessage' => 'The code is not valid.',
            'portalErrorSendVerificationCode' => 'The code could not be sent.'
        });

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.switchAuthenticationMode(
            CmdtConfigurationController.LOGIN_COMPONENT_NAME,
            CmdtConfigurationController.MODE_PASSWORDLESS_EMAIL,
            optionsJson
        );
        Test.stopTest();

        System.assert(result.recordCount >= 1, 'Settings should be deployed with the verified messages');
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Failed_Code_Verification_Message__c', 'The code is not valid.'), 'The failed code message should be saved');
        System.assert(containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Portal_Error_Send_Verification_Code__c', 'The code could not be sent.'), 'The send-code error should be saved');
    }

    @isTest
    static void getMemberProfilesForSiteReturnsEmptyWhenNetworkIdIsBlank() {
        Test.startTest();
        List<Map<String, String>> options = CmdtConfigurationController.getMemberProfilesForSite(null);
        Test.stopTest();

        System.assertEquals(0, options.size(), 'A blank Network Id should return no profile options');
    }

    @isTest
    static void isPersonAccountFieldRecognisesPersonAccountApiNames() {
        System.assertEquals(true, CmdtConfigurationController.isPersonAccountField('PersonEmail'), 'PersonEmail is a Person Account field');
        System.assertEquals(true, CmdtConfigurationController.isPersonAccountField('PersonMobilePhone'), 'PersonMobilePhone is a Person Account field');
        System.assertEquals(false, CmdtConfigurationController.isPersonAccountField('Email'), 'Email is used in both registration models');
        System.assertEquals(false, CmdtConfigurationController.isPersonAccountField('MobilePhone'), 'MobilePhone is used in both registration models');
        System.assertEquals(false, CmdtConfigurationController.isPersonAccountField('Personality__c'), 'Fields that only start with Person in lower case after Person should not match');
        System.assertEquals(false, CmdtConfigurationController.isPersonAccountField(null), 'A blank field name is not a Person Account field');
    }

    @isTest
    static void toDeveloperNameSanitisesValues() {
        System.assertEquals('First_Name', CmdtConfigurationController.toDeveloperName('First Name'));
        System.assertEquals('X123_Field', CmdtConfigurationController.toDeveloperName('123 Field'));
        System.assertEquals('', CmdtConfigurationController.toDeveloperName('   '));
        System.assertEquals(40, CmdtConfigurationController.toDeveloperName('A'.repeat(50)).length(), 'Developer names should be truncated to 40 characters');
    }

    @isTest
    static void deployCallbackPublishesSuccessEvent() {
        CmdtMetadataDeployCallback callback = new CmdtMetadataDeployCallback();

        Metadata.DeployResult success = new Metadata.DeployResult();
        success.status = Metadata.DeployStatus.Succeeded;
        success.id = CmdtConfigurationController.mockDeploymentId;

        Test.startTest();
        callback.handleResult(success, null);
        Test.stopTest();

        Experience_Cloud_CMDT_Deploy__e published = CmdtMetadataDeployCallback.lastPublishedEvent;
        System.assertNotEquals(null, published, 'A deployment event should be published on success');
        System.assertEquals(String.valueOf(CmdtConfigurationController.mockDeploymentId), published.Job_Id__c, 'The event should carry the deployment Job Id');
        System.assertEquals('Succeeded', published.Status__c, 'A successful deployment should publish the Succeeded status');
        System.assertEquals(null, published.Error_Message__c, 'A successful deployment should not publish an error message');
    }

    @isTest
    static void deployCallbackPublishesFailureEvent() {
        CmdtMetadataDeployCallback callback = new CmdtMetadataDeployCallback();

        Metadata.DeployResult failure = new Metadata.DeployResult();
        failure.status = Metadata.DeployStatus.Failed;
        failure.id = CmdtConfigurationController.mockDeploymentId;
        failure.errorMessage = 'Simulated failure';

        Test.startTest();
        callback.handleResult(failure, null);
        Test.stopTest();

        Experience_Cloud_CMDT_Deploy__e published = CmdtMetadataDeployCallback.lastPublishedEvent;
        System.assertNotEquals(null, published, 'A deployment event should be published on failure');
        System.assertEquals(String.valueOf(CmdtConfigurationController.mockDeploymentId), published.Job_Id__c, 'The event should carry the deployment Job Id');
        System.assertEquals('Failed', published.Status__c, 'A failed deployment should publish the Failed status');
        System.assert(published.Error_Message__c.contains('Simulated failure'), 'The failure reason should be published so the admin UI can show it');
    }

    @isTest
    static void deployCallbackIgnoresNullResult() {
        CmdtMetadataDeployCallback callback = new CmdtMetadataDeployCallback();

        Test.startTest();
        callback.handleResult(null, null);
        Test.stopTest();

        System.assertEquals(null, CmdtMetadataDeployCallback.lastPublishedEvent, 'No event should be published when there is no result');
    }

    @isTest
    static void adminContextReturnsDeployEventChannel() {
        Test.startTest();
        Map<String, Object> context = CmdtConfigurationController.getAdminContext();
        Test.stopTest();

        System.assertEquals(
            CmdtConfigurationController.deployEventChannel(),
            (String) context.get('deployEventChannel'),
            'The admin context should return the streaming channel used for deployment results'
        );
        System.assert(((String) context.get('deployEventChannel')).endsWith('Experience_Cloud_CMDT_Deploy__e'), 'The channel should point at the deployment Platform Event');
    }

    @isTest
    static void saveComponentSettingsRejectsBlankSelfRegistrationQuery() {
        Map<String, Object> settings = new Map<String, Object>{
            'developerName' => CmdtConfigurationController.DEFAULT_SELF_REG_SETTINGS_DEV_NAME,
            'masterLabel' => 'Self Registration Settings',
            'customQuery' => '',
            'enablePasswordlessLogin' => false,
            'createNotFound' => false
        };

        try {
            CmdtConfigurationController.saveComponentSettings(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, JSON.serialize(settings));
            System.assert(false, 'A blank custom query should be rejected for Self Registration');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the custom query is missing');
        }
    }

    private static Boolean containsField(Metadata.CustomMetadata record, String fieldName, Object expectedValue) {
        if (record == null || record.values == null) {
            return false;
        }
        for (Metadata.CustomMetadataValue fieldValue : record.values) {
            if (fieldValue.field == fieldName) {
                return String.valueOf(fieldValue.value) == String.valueOf(expectedValue);
            }
        }
        return false;
    }
}