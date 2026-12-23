/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Tests for CmdtConfigurationController and CmdtMetadataDeployCallback.
 *****************************************************************************************************/
@isTest
private class CmdtConfigurationControllerTest {

    private static final String CONFIGURATION_PERMISSION_SET = 'Custom_Experience_Cloud_Configuration_Access';

    private static Boolean isPersonAccountEnabled() {
        return Schema.sObjectType.Account.fields.getMap().containsKey('IsPersonAccount');
    }

    @testSetup
    static void grantConfigurationPermission() {
        PermissionSet configurationAccess = [SELECT Id FROM PermissionSet WHERE Name = :CONFIGURATION_PERMISSION_SET LIMIT 1];
        List<PermissionSetAssignment> existing = [
            SELECT Id FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :configurationAccess.Id
        ];
        if (existing.isEmpty()) {
            insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = configurationAccess.Id);
        }
    }

    @isTest
    static void internalUserWithoutPermissionIsRejected() {
        Profile standardProfile = [SELECT Id FROM Profile WHERE UserType = 'Standard' AND PermissionsModifyAllData = false LIMIT 1];
        String uniqueName = 'cmdtnoaccess' + System.now().getTime() + '@example.com';
        User withoutPermission = new User(
            Alias = 'cmdtno', Email = uniqueName, EmailEncodingKey = 'UTF-8', LastName = 'NoAccess',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Europe/London', Username = uniqueName
        );
        insert withoutPermission;

        System.runAs(withoutPermission) {
            try {
                CmdtConfigurationController.saveComponentSettings(CmdtConfigurationController.LOGIN_COMPONENT_NAME, '{"buttonLabel":"Login"}');
                System.assert(false, 'A user without the configuration permission must not be able to deploy settings');
            }
            catch (AuraHandledException ex) {
                System.assertEquals(null, CmdtConfigurationController.lastDeployedRecords, 'Nothing should be queued for deployment');
            }
        }
    }

    @isTest
    static void settingsAlwaysTargetTheRecordTheSiteReads() {
        Map<String, Object> settings = new Map<String, Object>{ 'developerName' => 'Some_Other_Record', 'buttonLabel' => 'Login' };

        CmdtConfigurationController.saveComponentSettings(CmdtConfigurationController.LOGIN_COMPONENT_NAME, JSON.serialize(settings));

        Metadata.CustomMetadata deployed = CmdtConfigurationController.lastDeployedRecords[0];
        System.assertEquals(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + SiteUtilities.LOGIN_LOGGING_RECORD, deployed.fullName, 'Login settings must deploy to Login_Logging, which is the record the site reads');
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
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME, null);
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
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, null);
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
            CmdtConfigurationController.getConfiguration('Unknown', null);
            System.assert(false, 'An unknown component type should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().contains('Login or Self Registration') || ex.getMessage().length() > 0, 'A handled exception should be thrown');
        }
    }

    @isTest
    static void saveComponentSettingsQueuesLoginMetadata() {
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME, null);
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
    static void sharedMappingCannotBeMovedToASite() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Email',
            'portalApiName' => 'Some_Site',
            'fieldName' => 'Email'
        };
        try {
            CmdtConfigurationController.assertMappingPortal(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, mapping);
            System.assert(false, 'Saving the ALL Email mapping with a site Portal API Name should be rejected');
        }
        catch (CmdtConfigurationController.CmdtConfigurationException ex) {
            System.assert(ex.getMessage().contains('cannot be moved'), 'The error should explain the mapping cannot be moved: ' + ex.getMessage());
        }
    }

    @isTest
    static void newMappingCannotDuplicateAFieldForTheSamePortal() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Email_Copy',
            'portalApiName' => 'ALL',
            'fieldName' => 'Email'
        };
        try {
            CmdtConfigurationController.assertMappingPortal(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, mapping);
            System.assert(false, 'A second ALL mapping for Email should be rejected');
        }
        catch (CmdtConfigurationController.CmdtConfigurationException ex) {
            System.assert(ex.getMessage().contains('already has a mapping'), 'The error should name the existing mapping: ' + ex.getMessage());
        }
    }

    @isTest
    static void newMappingMustTargetAnActiveSite() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Company_Unknown',
            'portalApiName' => 'Not_A_Real_Site_Name',
            'fieldName' => 'CompanyName'
        };
        try {
            CmdtConfigurationController.assertMappingPortal(CmdtConfigurationController.LOGIN_COMPONENT_NAME, mapping);
            System.assert(false, 'A Portal API Name that is not ALL or an active site should be rejected');
        }
        catch (CmdtConfigurationController.CmdtConfigurationException ex) {
            System.assert(ex.getMessage().length() > 0, 'An error should be raised');
        }
    }

    @isTest
    static void saveMappingStoresValidateEmailDomainOnRegistrationMapping() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Work_Email',
            'masterLabel' => 'Work Email',
            'portalApiName' => 'ALL',
            'displayOrder' => 21,
            'fieldType' => 'email',
            'fieldName' => 'Work_Email__c',
            'fieldLabel' => 'Work Email',
            'validateEmailDomain' => true,
            'emailDomainValidationMessage' => 'Use a company email address'
        };

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveMapping(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
            JSON.serialize(mapping)
        );
        Test.stopTest();

        System.assertEquals(1, result.recordCount, 'A single mapping record should be deployed');
        System.assert(
            containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Validate_Email_Domain__c', true),
            'Validate Email Domain should be stored on the Self Registration mapping'
        );
        System.assert(
            containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Email_Domain_Validation_Message__c', 'Use a company email address'),
            'Email Domain Validation Message should be stored on the Self Registration mapping'
        );
    }

    @isTest
    static void saveMappingOmitsValidateEmailDomainOnLoginMapping() {
        Map<String, Object> mapping = new Map<String, Object>{
            'developerName' => 'Login_Work_Email',
            'masterLabel' => 'Login Work Email',
            'portalApiName' => 'ALL',
            'displayOrder' => 21,
            'fieldType' => 'text',
            'fieldName' => 'Work_Email__c',
            'fieldLabel' => 'Work Email',
            'validateEmailDomain' => true,
            'emailDomainValidationMessage' => 'Use a company email address'
        };

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveMapping(
            CmdtConfigurationController.LOGIN_COMPONENT_NAME,
            JSON.serialize(mapping)
        );
        Test.stopTest();

        System.assertEquals(1, result.recordCount, 'A single Login mapping record should be deployed');
        for (Metadata.CustomMetadataValue fieldValue : CmdtConfigurationController.lastDeployedRecords[0].values) {
            System.assertNotEquals(
                'Validate_Email_Domain__c',
                fieldValue.field,
                'Login mappings do not have Validate Email Domain, so the field must not be deployed'
            );
            System.assertNotEquals(
                'Email_Domain_Validation_Message__c',
                fieldValue.field,
                'Login mappings do not have Email Domain Validation Message, so the field must not be deployed'
            );
        }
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

        Metadata.CustomMetadata password = findRecord('Custom_Login_Configuration.Password');
        System.assertNotEquals(null, password, 'The ALL password mapping should be updated when ALL switches to passwordless');
        System.assert(containsField(password, 'Active__c', false), 'Passwordless mode should deactivate the password mapping');
        System.assertEquals(null, findRecord('Custom_Login_Configuration.Email'), 'Email is used in passwordless Email mode and should not be deactivated');
    }

    @isTest
    static void switchingASiteModeNeverDeactivatesAllMappings() {
        String siteName = firstSiteName();
        if (siteName == null) {
            return;
        }
        Test.startTest();
        CmdtConfigurationController.saveAllSettings(
            JSON.serialize(settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME)),
            JSON.serialize(settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME)),
            CmdtConfigurationController.MODE_PASSWORD,
            JSON.serialize(new Map<String, Object>{ 'portalName' => siteName })
        );
        Test.stopTest();

        assertNoAllMappingDeactivated();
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
    static void switchSelfRegistrationToSmsWarnsAboutHiddenQueryBinds() {
        if (SiteUtilities.checkSMSLicence() == 0) {
            return;
        }
        Map<String, Object> settings = (Map<String, Object>) CmdtConfigurationController.getConfiguration(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, SiteUtilities.ALL_PORTALS).get('settings');
        if (!SiteUtilities.customQueryBindsHiddenByMode(String.valueOf(settings.get('customQuery')), true, true).contains('Email')) {
            return;
        }
        String optionsJson = JSON.serialize(new Map<String, Object>{
            'passwordlessProfileId' => [SELECT Name FROM Profile WHERE Id = :UserInfo.getProfileId()].Name
        });

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.switchAuthenticationMode(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
            CmdtConfigurationController.MODE_PASSWORDLESS_SMS,
            optionsJson
        );
        Test.stopTest();

        System.assert(String.join(result.warnings, ' ').contains(':Email'), 'Switching to SMS should warn that the Custom Query binds :Email');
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

    @isTest
    static void saveAllSettingsDeploysBothComponentsInOneJob() {
        Map<String, Object> loginSettings = settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME);
        Map<String, Object> selfRegSettings = settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        loginSettings.put('buttonLabel', 'Sign In Now');
        selfRegSettings.put('buttonLabel', 'Register Now');

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveAllSettings(
            JSON.serialize(loginSettings),
            JSON.serialize(selfRegSettings),
            CmdtConfigurationController.MODE_PASSWORD,
            null
        );
        Test.stopTest();

        System.assert(result.recordCount >= 2, 'Both settings records should be deployed in a single job');

        Metadata.CustomMetadata loginRecord = findRecord(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + loginSettings.get('developerName'));
        Metadata.CustomMetadata selfRegRecord = findRecord(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + selfRegSettings.get('developerName'));

        System.assertNotEquals(null, loginRecord, 'The Login Settings record should be deployed');
        System.assertNotEquals(null, selfRegRecord, 'The Self Registration Settings record should be deployed');
        System.assert(containsField(loginRecord, 'Button_Label__c', 'Sign In Now'), 'The Login button label should be deployed');
        System.assert(containsField(selfRegRecord, 'Button_Label__c', 'Register Now'), 'The Self Registration button label should be deployed');
        System.assert(containsField(loginRecord, 'Type__c', SiteUtilities.LOGIN_COMPONENT_NAME), 'The Login record should be typed Login');
        System.assert(containsField(selfRegRecord, 'Type__c', SiteUtilities.SELF_REG_COMPONENT_NAME), 'The Self Registration record should be typed Self Registration');
        System.assert(containsField(loginRecord, 'Enable_Passwordless_Login__c', false), 'Password mode should disable passwordless login on Login');
        System.assert(containsField(selfRegRecord, 'Enable_Passwordless_Login__c', false), 'Password mode should disable passwordless login on Self Registration');
    }

    @isTest
    static void saveAllSettingsDeactivatesMappingsTheModeDoesNotUse() {
        Test.startTest();
        CmdtConfigurationController.saveAllSettings(
            JSON.serialize(settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME)),
            JSON.serialize(settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME)),
            CmdtConfigurationController.MODE_PASSWORD,
            null
        );
        Test.stopTest();

        Metadata.CustomMetadata identifier = findRecord('Custom_Login_Configuration.Identifier');
        List<Custom_Login_Configuration__mdt> savedIdentifier = [SELECT Active__c FROM Custom_Login_Configuration__mdt WHERE DeveloperName = 'Identifier'];
        if (!savedIdentifier.isEmpty() && savedIdentifier[0].Active__c) {
            System.assertNotEquals(null, identifier, 'The passwordless identifier mapping should be updated in password mode');
            System.assert(containsField(identifier, 'Active__c', false), 'Password mode should deactivate the identifier mapping');
        }
        else {
            System.assert(identifier == null || containsField(identifier, 'Active__c', false), 'Password mode must not activate the identifier mapping');
        }
        for (Metadata.CustomMetadata record : CmdtConfigurationController.lastDeployedRecords) {
            Boolean passwordMapping = record.fullName.endsWith('.Password') || record.fullName.endsWith('.ConfirmPassword');
            System.assert(!(passwordMapping && containsField(record, 'Active__c', false)), 'Password mode must not deactivate a password mapping: ' + record.fullName);
        }
    }

    private static void assertNoAllMappingDeactivated() {
        Set<String> allMappingNames = new Set<String>();
        for (Custom_Login_Configuration__mdt mapping : [SELECT DeveloperName FROM Custom_Login_Configuration__mdt WHERE Portal_API_Name__c = 'ALL']) {
            allMappingNames.add('Custom_Login_Configuration.' + mapping.DeveloperName);
        }
        for (Custom_Registration_Configuration__mdt mapping : [SELECT DeveloperName FROM Custom_Registration_Configuration__mdt WHERE Portal_API_Name__c = 'ALL']) {
            allMappingNames.add('Custom_Registration_Configuration.' + mapping.DeveloperName);
        }
        for (Metadata.CustomMetadata record : CmdtConfigurationController.lastDeployedRecords) {
            System.assert(!(allMappingNames.contains(record.fullName) && containsField(record, 'Active__c', false)), 'Changing a site\'s mode must not deactivate an ALL mapping other sites use: ' + record.fullName);
        }
    }

    @isTest
    static void siteMappingsReplaceAllMappingsAndFollowTheSiteMode() {
        List<SObject> records = new List<SObject>{
            mappingRecord('ALL', 'Email', true),
            mappingRecord('ALL', 'FirstName', true),
            mappingRecord('ALL', 'LastName', true),
            mappingRecord('ALL', 'password', true),
            mappingRecord('ALL', 'identifier', true),
            mappingRecord('Partners', 'FirstName', true),
            mappingRecord('Partners', 'LastName', false),
            mappingRecord('Customers', 'Company', true)
        };

        List<SObject> partners = SiteUtilities.resolveMappingsForSite(records, 'Partners', false, false);
        System.assertEquals(new List<String>{ 'Email', 'password', 'FirstName' }, fieldNames(partners), 'A site mapping should replace the ALL mapping, an inactive one should hide it, and password mode should hide identifier');
        System.assertEquals('Partners', partners[2].get('Portal_API_Name__c'), 'The site\'s own FirstName mapping should be used');

        List<SObject> passwordless = SiteUtilities.resolveMappingsForSite(records, 'Customers', true, false);
        System.assertEquals(new List<String>{ 'Email', 'identifier', 'Company' }, fieldNames(passwordless), 'Passwordless mode should hide password, FirstName and LastName and show identifier');

        List<SObject> sms = SiteUtilities.resolveMappingsForSite(records, null, true, true);
        System.assertEquals(new List<String>{ 'identifier' }, fieldNames(sms), 'Outside a site only ALL mappings apply, and SMS mode hides Email, FirstName and LastName');
    }

    @isTest
    static void passwordlessModeDeactivatesFirstNameAndLastName() {
        List<SObject> activeRecords = new List<SObject>{
            registrationMappingRecord('First_Name_Partners', 'Partners', 'FirstName', true),
            registrationMappingRecord('Last_Name_Partners', 'Partners', 'LastName', true),
            registrationMappingRecord('Email_Partners', 'Partners', 'Email', true)
        };

        List<Metadata.CustomMetadata> passwordlessDeploy = new List<Metadata.CustomMetadata>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'Partners', activeRecords, true, false, 'Contact', new Map<String, Set<String>>(), passwordlessDeploy, new List<String>()
        );
        Map<String, Metadata.CustomMetadata> passwordlessByName = new Map<String, Metadata.CustomMetadata>();
        for (Metadata.CustomMetadata record : passwordlessDeploy) {
            passwordlessByName.put(record.fullName, record);
        }
        System.assert(containsField(passwordlessByName.get('Custom_Registration_Configuration.First_Name_Partners'), 'Active__c', false), 'Passwordless mode should deactivate FirstName');
        System.assert(containsField(passwordlessByName.get('Custom_Registration_Configuration.Last_Name_Partners'), 'Active__c', false), 'Passwordless mode should deactivate LastName');
        System.assert(!passwordlessByName.containsKey('Custom_Registration_Configuration.Email_Partners'), 'Passwordless Email mode should leave Email active');

        List<SObject> inactiveRecords = new List<SObject>{
            registrationMappingRecord('First_Name_Partners', 'Partners', 'FirstName', false),
            registrationMappingRecord('Last_Name_Partners', 'Partners', 'LastName', false)
        };
        List<Metadata.CustomMetadata> passwordDeploy = new List<Metadata.CustomMetadata>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'Partners', inactiveRecords, false, false, 'Contact', new Map<String, Set<String>>(), passwordDeploy, new List<String>()
        );
        Map<String, Metadata.CustomMetadata> passwordByName = new Map<String, Metadata.CustomMetadata>();
        for (Metadata.CustomMetadata record : passwordDeploy) {
            passwordByName.put(record.fullName, record);
        }
        System.assert(containsField(passwordByName.get('Custom_Registration_Configuration.First_Name_Partners'), 'Active__c', true), 'Password mode should reactivate FirstName');
        System.assert(containsField(passwordByName.get('Custom_Registration_Configuration.Last_Name_Partners'), 'Active__c', true), 'Password mode should reactivate LastName');
    }

    @isTest
    static void contactModelDeactivatesPersonAccountMappings() {
        List<SObject> records = new List<SObject>{
            registrationMappingRecord('PersonMailingCity_Partners', 'Partners', 'PersonMailingCity', true),
            registrationMappingRecord('PersonEmail_Partners', 'Partners', 'PersonEmail', false),
            registrationMappingRecord('PersonBirthdate', 'ALL', 'PersonBirthdate', true),
            registrationMappingRecord('FirstName_Partners', 'Partners', 'FirstName', true)
        };

        List<Metadata.CustomMetadata> contactDeploy = new List<Metadata.CustomMetadata>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'Partners', records, false, false, 'Contact', new Map<String, Set<String>>(), contactDeploy, new List<String>()
        );
        Map<String, Metadata.CustomMetadata> contactByName = new Map<String, Metadata.CustomMetadata>();
        for (Metadata.CustomMetadata record : contactDeploy) {
            contactByName.put(record.fullName, record);
        }
        Metadata.CustomMetadata mailingCity = contactByName.get('Custom_Registration_Configuration.PersonMailingCity_Partners');
        System.assertNotEquals(null, mailingCity, 'Contact mode should update the site\'s active Person* mapping');
        System.assert(containsField(mailingCity, 'Active__c', false), 'Contact mode should deactivate the site\'s Person* mapping');
        System.assert(!contactByName.containsKey('Custom_Registration_Configuration.PersonEmail_Partners'), 'Contact mode must not re-activate an inactive Person* mapping the mode would otherwise need');
        System.assert(!contactByName.containsKey('Custom_Registration_Configuration.PersonBirthdate'), 'Saving a site must not deactivate an ALL mapping other sites use');
        System.assert(!contactByName.containsKey('Custom_Registration_Configuration.FirstName_Partners'), 'Non Person* mappings should be left alone');

        List<Metadata.CustomMetadata> personAccountDeploy = new List<Metadata.CustomMetadata>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'Partners', records, false, false, 'Person Account', new Map<String, Set<String>>(), personAccountDeploy, new List<String>()
        );
        for (Metadata.CustomMetadata record : personAccountDeploy) {
            System.assert(!containsField(record, 'Active__c', false), 'Person Account mode should not deactivate Person* mappings: ' + record.fullName);
        }
    }

    @isTest
    static void contactAllSitesDefaultKeepsPersonMappingsPersonAccountSitesStillUse() {
        List<SObject> mappings = new List<SObject>{
            registrationMappingRecord('PersonEmail', 'ALL', 'PersonEmail', true),
            registrationMappingRecord('PersonBirthdate', 'ALL', 'PersonBirthdate', true),
            registrationMappingRecord('PersonBirthdate_Retail', 'Retail', 'PersonBirthdate', false)
        };
        List<Custom_Experience_Cloud_Setting__mdt> selfRegSettings = new List<Custom_Experience_Cloud_Setting__mdt>{
            selfRegSetting('ALL', 'Contact'),
            selfRegSetting('Retail', 'Person Account'),
            selfRegSetting('Partners', 'Contact')
        };

        Map<String, Set<String>> sitesByField = CmdtConfigurationController.sitesUsingAllMappingsInTheirModel(selfRegSettings, mappings);
        System.assertEquals(new Set<String>{ 'Retail' }, sitesByField.get('personemail'), 'Retail creates Person Accounts and inherits the ALL PersonEmail mapping');
        System.assert(!sitesByField.containsKey('personbirthdate'), 'Retail has its own PersonBirthdate mapping, so the ALL one is unused');

        List<Metadata.CustomMetadata> toDeploy = new List<Metadata.CustomMetadata>();
        List<String> warnings = new List<String>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'ALL', mappings, false, false, 'Contact', sitesByField, toDeploy, warnings
        );
        Set<String> deactivated = new Set<String>();
        for (Metadata.CustomMetadata record : toDeploy) {
            if (containsField(record, 'Active__c', false)) {
                deactivated.add(record.fullName);
            }
        }
        System.assert(deactivated.contains('Custom_Registration_Configuration.PersonBirthdate'), 'An ALL Person* mapping no Person Account site uses should be deactivated');
        System.assert(!deactivated.contains('Custom_Registration_Configuration.PersonEmail'), 'An ALL Person* mapping a Person Account site uses should stay active');
        List<String> keptWarnings = new List<String>();
        for (String warning : warnings) {
            if (warning.contains('was left active')) {
                keptWarnings.add(warning);
            }
        }
        System.assertEquals(1, keptWarnings.size(), 'Only the kept mapping should be reported: ' + warnings);
        System.assert(keptWarnings[0].contains('PersonEmail') && keptWarnings[0].contains('Retail'), 'The warning should name the field and the site: ' + keptWarnings[0]);
    }

    @isTest
    static void contactSitesNeverShowPersonAccountMappings() {
        List<SObject> records = new List<SObject>{
            mappingRecord('ALL', 'Email', true),
            mappingRecord('ALL', 'PersonEmail', true),
            mappingRecord('ALL', 'PersonBirthdate', true)
        };
        System.assertEquals(new List<String>{ 'Email' }, fieldNames(SiteUtilities.resolveMappingsForSite(records, 'Partners', false, false, 'Contact')), 'A Contact site should not show Person* mappings');
        System.assertEquals(new List<String>{ 'PersonEmail', 'PersonBirthdate' }, fieldNames(SiteUtilities.resolveMappingsForSite(records, 'Retail', false, false, 'Person Account')), 'A Person Account site should show PersonEmail in place of Email');
        System.assertEquals(new List<String>{ 'Email', 'PersonEmail', 'PersonBirthdate' }, fieldNames(SiteUtilities.resolveMappingsForSite(records, 'Retail', false, false, null)), 'Without a model every active mapping is shown');

        List<SObject> withoutPair = new List<SObject>{
            mappingRecord('ALL', 'Email', true),
            mappingRecord('ALL', 'PersonEmail', false)
        };
        System.assertEquals(new List<String>{ 'Email' }, fieldNames(SiteUtilities.resolveMappingsForSite(withoutPair, 'Retail', false, false, 'Person Account')), 'A Person Account site keeps Email when PersonEmail is not shown');
    }

    @isTest
    static void personAccountModelSwapsStandardFieldsForPersonPairs() {
        List<SObject> records = new List<SObject>{
            registrationMappingRecord('Email_Retail', 'Retail', 'Email', true),
            registrationMappingRecord('PersonEmail', 'ALL', 'PersonEmail', false),
            registrationMappingRecord('Birthdate_Retail', 'Retail', 'Birthdate', true),
            registrationMappingRecord('PersonBirthdate_Retail', 'Retail', 'PersonBirthdate', false),
            registrationMappingRecord('FirstName_Retail', 'Retail', 'FirstName', true)
        };

        Map<String, Boolean> personAccount = activeChanges(records, 'Retail', 'Person Account');
        System.assertEquals(true, personAccount.get('PersonEmail'), 'Person Account should activate PersonEmail');
        System.assertEquals(false, personAccount.get('Email_Retail'), 'Person Account should deactivate Email when PersonEmail replaces it');
        System.assertEquals(true, personAccount.get('PersonBirthdate_Retail'), 'Person Account should activate PersonBirthdate');
        System.assertEquals(false, personAccount.get('Birthdate_Retail'), 'Person Account should deactivate Birthdate when PersonBirthdate replaces it');
        System.assert(!personAccount.containsKey('FirstName_Retail'), 'FirstName has no Person* pair, so it is left alone');

        List<SObject> swapped = new List<SObject>{
            registrationMappingRecord('Email_Retail', 'Retail', 'Email', false),
            registrationMappingRecord('PersonEmail_Retail', 'Retail', 'PersonEmail', true),
            registrationMappingRecord('MobilePhone_Retail', 'Retail', 'MobilePhone', false),
            registrationMappingRecord('PersonMobilePhone_Retail', 'Retail', 'PersonMobilePhone', true),
            registrationMappingRecord('countryCode', 'ALL', 'countryCode', true)
        };
        Map<String, Boolean> contact = activeChanges(swapped, 'Retail', 'Contact');
        System.assertEquals(true, contact.get('Email_Retail'), 'Contact should activate Email');
        System.assertEquals(false, contact.get('PersonEmail_Retail'), 'Contact should deactivate PersonEmail');
        System.assertEquals(false, contact.get('PersonMobilePhone_Retail'), 'Contact should deactivate PersonMobilePhone');
        System.assert(!contact.containsKey('MobilePhone_Retail'), 'Password mode does not use MobilePhone, so it is not activated');
    }

    @isTest
    static void personAccountAllSitesDefaultKeepsEmailContactSitesStillUse() {
        List<SObject> mappings = new List<SObject>{
            registrationMappingRecord('Email', 'ALL', 'Email', true),
            registrationMappingRecord('PersonEmail', 'ALL', 'PersonEmail', true)
        };
        List<Custom_Experience_Cloud_Setting__mdt> selfRegSettings = new List<Custom_Experience_Cloud_Setting__mdt>{
            selfRegSetting('ALL', 'Person Account'),
            selfRegSetting('Partners', 'Contact')
        };
        Map<String, Set<String>> sitesByField = CmdtConfigurationController.sitesUsingAllMappingsInTheirModel(selfRegSettings, mappings);
        System.assertEquals(new Set<String>{ 'Partners' }, sitesByField.get('email'), 'Partners is a Contact site using the ALL Email mapping');

        List<Metadata.CustomMetadata> toDeploy = new List<Metadata.CustomMetadata>();
        List<String> warnings = new List<String>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, 'ALL', mappings, false, false, 'Person Account', sitesByField, toDeploy, warnings
        );
        for (Metadata.CustomMetadata record : toDeploy) {
            System.assert(!(record.fullName == 'Custom_Registration_Configuration.Email' && containsField(record, 'Active__c', false)), 'The ALL Email mapping a Contact site uses should stay active');
        }
        System.assert(String.join(warnings, ' ').contains('Email was left active because Partners'), 'The kept Email mapping should be reported: ' + warnings);
    }

    @isTest
    static void customQueryBindsWorkForEitherFieldOfAPair() {
        Map<String, Object> binds = SiteUtilities.withPairedFieldBinds(new Map<String, Object>{
            'PersonEmail' => 'person@example.com',
            'MobilePhone' => '07700900123'
        });
        System.assertEquals('person@example.com', binds.get('Email'), 'PersonEmail should also bind as :Email');
        System.assertEquals('07700900123', binds.get('PersonMobilePhone'), 'MobilePhone should also bind as :PersonMobilePhone');

        Map<String, Object> both = SiteUtilities.withPairedFieldBinds(new Map<String, Object>{
            'Email' => 'standard@example.com',
            'PersonEmail' => 'person@example.com'
        });
        System.assertEquals('standard@example.com', both.get('Email'), 'A submitted value is never overwritten by its pair');
    }

    private static Map<String, Boolean> activeChanges(List<SObject> records, String portalName, String registrationModel) {
        List<Metadata.CustomMetadata> toDeploy = new List<Metadata.CustomMetadata>();
        CmdtConfigurationController.addMappingActiveChanges(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME, portalName, records, false, false, registrationModel, new Map<String, Set<String>>(), toDeploy, new List<String>()
        );
        Map<String, Boolean> activeByName = new Map<String, Boolean>();
        for (Metadata.CustomMetadata record : toDeploy) {
            activeByName.put(record.fullName.substringAfter('.'), containsField(record, 'Active__c', true));
        }
        return activeByName;
    }

    private static Custom_Experience_Cloud_Setting__mdt selfRegSetting(String portalName, String objectCreateType) {
        return (Custom_Experience_Cloud_Setting__mdt) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{
                'DeveloperName' => 'Self_Reg_' + portalName,
                'Type__c' => 'Self Registration',
                'Portal_Name__c' => portalName,
                'Object_Create_Type__c' => objectCreateType
            }),
            Custom_Experience_Cloud_Setting__mdt.class
        );
    }

    private static SObject registrationMappingRecord(String developerName, String portalName, String fieldName, Boolean active) {
        return (SObject) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{
                'DeveloperName' => developerName,
                'MasterLabel' => developerName,
                'Portal_API_Name__c' => portalName,
                'Field_Name__c' => fieldName,
                'Active__c' => active
            }),
            Custom_Registration_Configuration__mdt.class
        );
    }

    private static SObject mappingRecord(String portalName, String fieldName, Boolean active) {
        return (SObject) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{ 'Portal_API_Name__c' => portalName, 'Field_Name__c' => fieldName, 'Active__c' => active }),
            Custom_Login_Configuration__mdt.class
        );
    }

    private static List<String> fieldNames(List<SObject> records) {
        List<String> names = new List<String>();
        for (SObject record : records) {
            names.add((String) record.get('Field_Name__c'));
        }
        return names;
    }

    @isTest
    static void saveAllSettingsRejectsUnknownMode() {
        try {
            CmdtConfigurationController.saveAllSettings(
                JSON.serialize(settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME)),
                JSON.serialize(settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME)),
                'magic-link',
                null
            );
            System.assert(false, 'An unknown mode should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown for an unknown mode');
        }
    }

    @isTest
    static void saveAllSettingsPasswordlessRequiresProfile() {
        Map<String, Object> selfRegSettings = settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        selfRegSettings.put('passwordlessProfileId', '');

        try {
            CmdtConfigurationController.saveAllSettings(
                JSON.serialize(settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME)),
                JSON.serialize(selfRegSettings),
                CmdtConfigurationController.MODE_PASSWORDLESS_EMAIL,
                null
            );
            System.assert(false, 'A passwordless mode should require a member profile');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the passwordless profile is missing');
        }
    }

    @isTest
    static void saveAllSettingsRejectsBlankSelfRegistrationQuery() {
        Map<String, Object> selfRegSettings = settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        selfRegSettings.put('customQuery', '');

        try {
            CmdtConfigurationController.saveAllSettings(
                JSON.serialize(settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME)),
                JSON.serialize(selfRegSettings),
                CmdtConfigurationController.MODE_PASSWORD,
                null
            );
            System.assert(false, 'A blank custom query should be rejected for Self Registration');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown when the custom query is missing');
        }
    }

    @isTest
    static void saveComponentSettingsStoresEmailDomainValidatorClass() {
        Map<String, Object> settings = settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        settings.put('emailDomainValidatorClass', 'BlockedEmailDomainValidator');
        settings.put('blockedEmailDomains', 'gmail.com\nyahoo.com');

        Test.startTest();
        CmdtConfigurationController.DeployResult result = CmdtConfigurationController.saveComponentSettings(
            CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
            JSON.serialize(settings)
        );
        Test.stopTest();

        System.assertEquals(1, result.recordCount, 'The Self Registration settings record should be deployed');
        System.assert(
            containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Email_Domain_Validator_Class__c', 'BlockedEmailDomainValidator'),
            'The validator class name should be deployed'
        );
        System.assert(
            containsField(CmdtConfigurationController.lastDeployedRecords[0], 'Blocked_Email_Domains__c', 'gmail.com\nyahoo.com'),
            'The blocked domain list should be deployed'
        );
    }

    @isTest
    static void saveComponentSettingsRejectsUnknownEmailDomainValidator() {
        Map<String, Object> settings = settingsFor(CmdtConfigurationController.SELF_REG_COMPONENT_NAME);
        settings.put('emailDomainValidatorClass', 'NotARealClassName');

        try {
            CmdtConfigurationController.saveComponentSettings(
                CmdtConfigurationController.SELF_REG_COMPONENT_NAME,
                JSON.serialize(settings)
            );
            System.assert(false, 'An unknown validator class should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should describe the invalid class');
        }
    }

    private static Map<String, Object> settingsFor(String componentType) {
        Map<String, Object> configuration = CmdtConfigurationController.getConfiguration(componentType, null);
        return (Map<String, Object>) configuration.get('settings');
    }

    private static String firstSiteName() {
        for (Object siteObj : (List<Object>) CmdtConfigurationController.getAdminContext().get('sites')) {
            String value = (String) ((Map<String, Object>) siteObj).get('value');
            if (String.isNotBlank(value)) {
                return value;
            }
        }
        return null;
    }

    private static Custom_Experience_Cloud_Setting__mdt settingRecord(String developerName, String portalName) {
        return (Custom_Experience_Cloud_Setting__mdt) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{ 'DeveloperName' => developerName, 'Portal_Name__c' => portalName }),
            Custom_Experience_Cloud_Setting__mdt.class
        );
    }

    @isTest
    static void packagedSettingsAreTheAllSitesDefault() {
        Map<String, Object> settings = settingsFor(CmdtConfigurationController.LOGIN_COMPONENT_NAME);

        System.assertEquals(SiteUtilities.ALL_PORTALS, settings.get('portalName'), 'A blank portal name should load the All sites settings');
        System.assertEquals(SiteUtilities.LOGIN_LOGGING_RECORD, settings.get('developerName'), 'All sites should use the packaged Login record');
        System.assertEquals(true, settings.get('exists'), 'The packaged record should exist');
    }

    @isTest
    static void sitePrefersItsOwnRecordThenThePackagedDefault() {
        String loginType = SiteUtilities.LOGIN_COMPONENT_NAME;
        Custom_Experience_Cloud_Setting__mdt packaged = settingRecord(SiteUtilities.LOGIN_LOGGING_RECORD, 'ALL');
        Custom_Experience_Cloud_Setting__mdt otherDefault = settingRecord('Another_Default', null);
        Custom_Experience_Cloud_Setting__mdt siteRecord = settingRecord('Login_Partners', 'Partners');

        List<Custom_Experience_Cloud_Setting__mdt> candidates = new List<Custom_Experience_Cloud_Setting__mdt>{ otherDefault, packaged, siteRecord };
        System.assertEquals('Login_Partners', SiteUtilities.selectSettingForPortal(candidates, loginType, 'Partners').DeveloperName, 'A site should use its own record');
        System.assertEquals(SiteUtilities.LOGIN_LOGGING_RECORD, SiteUtilities.selectSettingForPortal(candidates, loginType, 'Customers').DeveloperName, 'A site without a record should use the packaged ALL record');
        System.assertEquals(SiteUtilities.LOGIN_LOGGING_RECORD, SiteUtilities.selectSettingForPortal(candidates, loginType, null).DeveloperName, 'Outside a site the packaged ALL record should be used');
        System.assertEquals('Another_Default', SiteUtilities.selectSettingForPortal(new List<Custom_Experience_Cloud_Setting__mdt>{ otherDefault, siteRecord }, loginType, 'Customers').DeveloperName, 'A blank Portal Name counts as ALL');
        System.assertEquals(null, SiteUtilities.selectSettingForPortal(new List<Custom_Experience_Cloud_Setting__mdt>{ siteRecord }, loginType, 'Customers'), 'Another site\'s record must never be used');
    }

    @isTest
    static void unknownPortalNameIsRejected() {
        try {
            CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME, 'Not_A_Real_Site_Name');
            System.assert(false, 'A portal name that is not an active site should be rejected');
        }
        catch (AuraHandledException ex) {
            System.assert(ex.getMessage().length() > 0, 'A handled exception should be thrown for an unknown site');
        }
    }

    @isTest
    static void savingForASiteCreatesThatSitesRecords() {
        String siteName = firstSiteName();
        if (siteName == null) {
            return;
        }

        Map<String, Object> login = (Map<String, Object>) CmdtConfigurationController.getConfiguration(CmdtConfigurationController.LOGIN_COMPONENT_NAME, siteName).get('settings');
        Map<String, Object> selfReg = (Map<String, Object>) CmdtConfigurationController.getConfiguration(CmdtConfigurationController.SELF_REG_COMPONENT_NAME, siteName).get('settings');
        if (login.get('exists') == true) {
            return;
        }
        System.assertEquals(true, login.get('inheritsFromAll'), 'A site without its own record should be shown the All sites values');
        System.assertNotEquals(null, selfReg.get('customQuery'), 'A new site record should be pre-populated from the All sites record');

        Test.startTest();
        CmdtConfigurationController.saveAllSettings(
            JSON.serialize(login),
            JSON.serialize(selfReg),
            CmdtConfigurationController.MODE_PASSWORD,
            JSON.serialize(new Map<String, Object>{ 'portalName' => siteName })
        );
        Test.stopTest();

        Metadata.CustomMetadata loginRecord = findRecord(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + login.get('developerName'));
        Metadata.CustomMetadata selfRegRecord = findRecord(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + selfReg.get('developerName'));
        System.assertNotEquals(null, loginRecord, 'A Login record for the site should be deployed');
        System.assertNotEquals(null, selfRegRecord, 'A Self Registration record for the site should be deployed');
        System.assertNotEquals(CmdtConfigurationController.SETTINGS_METADATA_TYPE + '.' + SiteUtilities.LOGIN_LOGGING_RECORD, loginRecord.fullName, 'The packaged record must not be overwritten');
        System.assert(containsField(loginRecord, 'Portal_Name__c', siteName), 'The site record should store the Site API name');
        System.assert(containsField(loginRecord, 'Type__c', SiteUtilities.LOGIN_COMPONENT_NAME), 'The Login record should be typed Login');
        System.assert(containsField(selfRegRecord, 'Type__c', SiteUtilities.SELF_REG_COMPONENT_NAME), 'The Self Registration record should be typed Self Registration');
    }

    @isTest
    static void siteRecordNamesFitTheMetadataLimits() {
        String longSite = 'A'.repeat(60);
        String developerName = CmdtConfigurationController.newSettingsDeveloperName(SiteUtilities.SELF_REG_COMPONENT_NAME, longSite);
        System.assert(developerName.startsWith('Self_Reg_'), 'Site records should be named after the component');
        System.assert(developerName.length() <= 40, 'Developer names are limited to 40 characters');
        System.assert(CmdtConfigurationController.settingsLabel(SiteUtilities.LOGIN_COMPONENT_NAME, longSite).length() <= 40, 'Labels are limited to 40 characters');
        System.assertEquals(SiteUtilities.LOGIN_LOGGING_RECORD, CmdtConfigurationController.newSettingsDeveloperName(SiteUtilities.LOGIN_COMPONENT_NAME, SiteUtilities.ALL_PORTALS), 'All sites uses the packaged record');
    }

    @isTest
    static void allSitesProfilesAreMembersOfEverySite() {
        List<Map<String, String>> options = CmdtConfigurationController.getMemberProfilesForSite(SiteUtilities.ALL_PORTALS);
        System.assertNotEquals(null, options, 'A list should always be returned for All sites');
    }

    private static Metadata.CustomMetadata findRecord(String fullName) {
        for (Metadata.CustomMetadata record : CmdtConfigurationController.lastDeployedRecords) {
            if (record.fullName == fullName) {
                return record;
            }
        }
        return null;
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