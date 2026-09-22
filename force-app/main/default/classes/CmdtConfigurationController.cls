/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Internal admin controller used by the cmdtConfigurationAdmin LWC to read and deploy
 *                  Custom Metadata for Experience Cloud Login and Self Registration.
 * SPECIAL NOTES  : Custom Metadata cannot be updated with DML. Changes are queued through the Apex
 *                  Metadata API (Metadata.Operations.enqueueDeployment) and applied asynchronously.
 *****************************************************************************************************/
public with sharing class CmdtConfigurationController {

    public static final String LOGIN_COMPONENT_NAME = SiteUtilities.LOGIN_COMPONENT_NAME;
    public static final String SELF_REG_COMPONENT_NAME = SiteUtilities.SELF_REG_COMPONENT_NAME;
    public static final String SETTINGS_METADATA_TYPE = 'Custom_Experience_Cloud_Setting';
    public static final String LOGIN_MAPPING_TYPE = 'Custom_Login_Configuration';
    public static final String REGISTRATION_MAPPING_TYPE = 'Custom_Registration_Configuration';
    public static final String DEFAULT_LOGIN_SETTINGS_DEV_NAME = 'Login_Settings';
    public static final String DEFAULT_SELF_REG_SETTINGS_DEV_NAME = 'Self_Registration_Settings';
    public static final String MODE_PASSWORD = 'password';
    public static final String MODE_PASSWORDLESS_EMAIL = 'passwordless-email';
    public static final String MODE_PASSWORDLESS_SMS = 'passwordless-sms';

    private static final Set<String> PASSWORD_FIELD_NAMES = new Set<String>{'password', 'confirmPassword'};
    private static final Set<String> LOGIN_PASSWORD_FIELD_NAMES = new Set<String>{'password'};
    private static final Set<String> SELF_REG_PASSWORD_FIELD_NAMES = new Set<String>{'password', 'confirmPassword'};
    private static final Set<String> PASSWORDLESS_FIELD_NAMES = new Set<String>{'identifier', 'verificationCode'};
    private static final Set<String> PASSWORDLESS_SMS_FIELD_NAMES = new Set<String>{'MobilePhone', 'PersonMobilePhone', 'countryCode'};
    private static final Set<String> EMAIL_FIELD_NAMES = new Set<String>{'Email', 'PersonEmail'};
    private static final Pattern PERSON_ACCOUNT_FIELD_PATTERN = Pattern.compile('^Person[A-Z].*');
    private static final Set<String> COMMUNITY_PROFILE_USER_TYPES = new Set<String>{
        'CspLitePortal', 'PowerCustomerSuccess', 'PowerPartner', 'CustomerSuccess'
    };
    private static final Set<String> VALID_MODES = new Set<String>{MODE_PASSWORD, MODE_PASSWORDLESS_EMAIL, MODE_PASSWORDLESS_SMS};
    private static final Pattern DEVELOPER_NAME_PATTERN = Pattern.compile('^[A-Za-z][A-Za-z0-9_]{0,39}$');

    private static final List<String> MAPPING_CUSTOM_FIELDS = new List<String>{
        'Active__c', 'Portal_API_Name__c', 'Display_Order__c', 'Field_Type__c', 'Field_Name__c',
        'Field_Label__c', 'Field_Class__c', 'Minimum_Value__c', 'Field_Under_Minimum_Range_Message__c',
        'Maximum_Value__c', 'Field_Over_Max_Range_Message__c', 'Field_Min_Length__c', 'Field_Message_Too_Short__c',
        'Field_Max_Length__c', 'Field_Label_Variant__c', 'Field_Date_Style__c', 'Field_Show_Icon__c',
        'Field_Icon_Name__c', 'Field_Icon_Class__c', 'Field_Parent_Class__c', 'Field_Toggle_Icon_Name__c',
        'Field_Toggle_Type__c', 'Field_Allow_Auto_Complete__c', 'Field_Message_Too_Long__c',
        'Field_Picklist_Options__c', 'Field_Placeholder__c', 'Field_Message__c', 'Field_Validation_REGEX__c',
        'Field_Required__c', 'Field_Required_Message__c', 'Field_Help_Text__c'
    };

    private static final Map<String, String> SETTINGS_FIELD_MAP = new Map<String, String>{
        'loggingEnabled' => 'Enable__c',
        'buttonLabel' => 'Button_Label__c',
        'buttonWaitingMessage' => 'Button_Waiting_Message__c',
        'buttonAwaitingCodeMessage' => 'Button_Awaiting_Code_Message__c',
        'portalRedirect' => 'Portal_Redirect__c',
        'enablePasswordlessLogin' => 'Enable_Passwordless_Login__c',
        'passwordlessMethod' => 'Passwordless_Method__c',
        'passwordlessProfileId' => 'Passwordless_Profile_Id__c',
        'failedCodeVerificationMessage' => 'Failed_Code_Verification_Message__c',
        'portalErrorSendVerificationCode' => 'Portal_Error_Send_Verification_Code__c',
        'blockUserErrorMessage' => 'Block_User_Error_Message__c',
        'incorrectUserCredentialsErrorMessage' => 'Incorrect_User_Credentials_Error__c',
        'userLockedOutErrorMessage' => 'User_Locked_Out_Error_Message__c',
        'customQuery' => 'Custom_Query__c',
        'accessLevelMode' => 'Access_Level_Mode__c',
        'sendEmailConfirmation' => 'Send_Email_Confirmation__c',
        'passwordMatchError' => 'Password_Match_Error__c',
        'usernameTakenMessage' => 'Username_Taken_Message__c',
        'noRecordFoundError' => 'No_Record_Found_Error__c',
        'multipleRecordsFoundError' => 'Multiple_Records_Found_Error__c',
        'errorOnCreate' => 'Error_On_Create__c',
        'portalLoginError' => 'Portal_Login_Error__c',
        'portalRegistrationError' => 'Portal_Registration_Error__c',
        'portalRegistrationUserExists' => 'Portal_Registration_User_Exists__c',
        'createNotFound' => 'Create_Not_Found__c',
        'objectCreateType' => 'Object_Create_Type__c',
        'personAccountRecordTypeId' => 'Person_Account_Record_Type__c',
        'accountId' => 'Account_Id__c'
    };

    private static final Map<String, String> MAPPING_FIELD_MAP = new Map<String, String>{
        'active' => 'Active__c',
        'portalApiName' => 'Portal_API_Name__c',
        'displayOrder' => 'Display_Order__c',
        'fieldType' => 'Field_Type__c',
        'fieldName' => 'Field_Name__c',
        'fieldLabel' => 'Field_Label__c',
        'fieldClass' => 'Field_Class__c',
        'minimumValue' => 'Minimum_Value__c',
        'fieldUnderMinimumRangeMessage' => 'Field_Under_Minimum_Range_Message__c',
        'maximumValue' => 'Maximum_Value__c',
        'fieldOverMaximumRangeMessage' => 'Field_Over_Max_Range_Message__c',
        'fieldMinLength' => 'Field_Min_Length__c',
        'fieldMessageTooShort' => 'Field_Message_Too_Short__c',
        'fieldMaxLength' => 'Field_Max_Length__c',
        'fieldLabelVariant' => 'Field_Label_Variant__c',
        'fieldDateStyle' => 'Field_Date_Style__c',
        'fieldShowIcon' => 'Field_Show_Icon__c',
        'fieldIconName' => 'Field_Icon_Name__c',
        'fieldIconClass' => 'Field_Icon_Class__c',
        'fieldParentClass' => 'Field_Parent_Class__c',
        'fieldToggleIconName' => 'Field_Toggle_Icon_Name__c',
        'fieldToggleType' => 'Field_Toggle_Type__c',
        'fieldAllowAutoComplete' => 'Field_Allow_Auto_Complete__c',
        'fieldMessageTooLong' => 'Field_Message_Too_Long__c',
        'fieldPicklistOptions' => 'Field_Picklist_Options__c',
        'fieldPlaceholder' => 'Field_Placeholder__c',
        'fieldMessage' => 'Field_Message__c',
        'fieldValidationRegex' => 'Field_Validation_REGEX__c',
        'fieldRequired' => 'Field_Required__c',
        'fieldRequiredMessage' => 'Field_Required_Message__c',
        'fieldHelpText' => 'Field_Help_Text__c'
    };

    private static final Set<String> BOOLEAN_SETTINGS_FIELDS = new Set<String>{
        'loggingEnabled', 'enablePasswordlessLogin', 'sendEmailConfirmation', 'createNotFound'
    };
    private static final Set<String> BOOLEAN_MAPPING_FIELDS = new Set<String>{
        'active', 'fieldShowIcon', 'fieldAllowAutoComplete', 'fieldRequired'
    };
    private static final Set<String> NUMBER_MAPPING_FIELDS = new Set<String>{
        'displayOrder', 'fieldMinLength', 'fieldMaxLength'
    };

    @TestVisible
    static List<Metadata.CustomMetadata> lastDeployedRecords;
    @TestVisible
    static Id mockDeploymentId = '0Af000000000001AAA';

    /**
     * @description Thrown when the current user is not allowed to use the configuration utility, or the request is invalid.
     */
    public class CmdtConfigurationException extends Exception {}

    /**
     * @description Result returned to the LWC after a Custom Metadata deployment is queued.
     */
    public class DeployResult {
        @AuraEnabled public String jobId;
        @AuraEnabled public String message;
        @AuraEnabled public Integer recordCount;
        @AuraEnabled public List<String> warnings;
    }

    /**
     * @description Loads picklist values, site names, record types and licence flags used by the admin UI.
     * Called once when the component is opened.
     */
    @AuraEnabled
    public static Map<String, Object> getAdminContext() {
        try {
            assertInternalUser();

            Map<String, Object> context = new Map<String, Object>();
            context.put('fieldTypes', describePicklist(Custom_Registration_Configuration__mdt.Field_Type__c));
            context.put('fieldLabelVariants', describePicklist(Custom_Registration_Configuration__mdt.Field_Label_Variant__c));
            context.put('fieldDateStyles', describePicklist(Custom_Registration_Configuration__mdt.Field_Date_Style__c));
            context.put('fieldToggleTypes', describePicklist(Custom_Registration_Configuration__mdt.Field_Toggle_Type__c));
            context.put('accessLevelModes', describePicklist(Custom_Experience_Cloud_Setting__mdt.Access_Level_Mode__c));
            context.put('objectCreateTypes', describePicklist(Custom_Experience_Cloud_Setting__mdt.Object_Create_Type__c));
            context.put('passwordlessMethods', describePicklist(Custom_Experience_Cloud_Setting__mdt.Passwordless_Method__c));
            context.put('sites', getSiteOptions());
            context.put('portalApiNames', getPortalApiNameOptions());
            context.put('personAccountRecordTypes', getPersonAccountRecordTypeOptions());
            context.put('deployEventChannel', deployEventChannel());
            context.put('smsLicensed', SiteUtilities.checkSMSLicence() > 0);
            context.put('personAccountsEnabled', Schema.sObjectType.Account.fields.getMap().containsKey('IsPersonAccount'));
            return context;
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to load configuration options. ' + ex.getMessage());
        }
    }

    /**
     * @description Returns community-licence profiles that are members of the selected Experience Cloud site.
     * @param networkId the Network Id of the site
     */
    @AuraEnabled
    public static List<Map<String, String>> getMemberProfilesForSite(String networkId) {
        try {
            assertInternalUser();
            return queryMemberProfilesForSite(networkId);
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to load member profiles for the selected site. ' + ex.getMessage());
        }
    }

    /**
     * @description Loads the Custom Experience Cloud Setting record and field mappings for Login or Self Registration.
     */
    @AuraEnabled
    public static Map<String, Object> getConfiguration(String componentType) {
        try {
            assertInternalUser();
            String resolvedType = resolveComponentType(componentType);

            Map<String, Object> payload = new Map<String, Object>();
            payload.put('componentType', resolvedType);
            payload.put('settings', getSettingsMap(resolvedType));
            payload.put('mappings', getMappingMaps(resolvedType));
            payload.put('authenticationMode', deriveAuthenticationMode((Map<String, Object>) payload.get('settings')));
            return payload;
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to load configuration. ' + ex.getMessage());
        }
    }

    /**
     * @description Deploys the Custom Experience Cloud Setting record for the selected component.
     * @param componentType 'Login' or 'Self Registration'
     * @param settingsJson JSON object of camelCase setting keys
     */
    @AuraEnabled
    public static DeployResult saveComponentSettings(String componentType, String settingsJson) {
        try {
            assertInternalUser();
            String resolvedType = resolveComponentType(componentType);
            Map<String, Object> settings = parseJsonObject(settingsJson, 'Component settings');
            validateComponentSettings(resolvedType, settings);

            String developerName = resolveSettingsDeveloperName(resolvedType, settings);
            String masterLabel = String.isNotBlank(convertToString(settings.get('masterLabel')))
                ? convertToString(settings.get('masterLabel'))
                : (resolvedType == LOGIN_COMPONENT_NAME ? 'Login Settings' : 'Self Registration Settings');

            settings.put('type', resolvedType);
            Metadata.CustomMetadata record = buildCustomMetadata(SETTINGS_METADATA_TYPE, developerName, masterLabel, settings, SETTINGS_FIELD_MAP, BOOLEAN_SETTINGS_FIELDS, new Set<String>());
            return enqueueDeployment(new List<Metadata.CustomMetadata>{ record });
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (AuraHandledException ex) {
            throw ex;
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to save component settings. ' + ex.getMessage());
        }
    }

    /**
     * @description Creates or updates a field mapping Custom Metadata record.
     * @param componentType 'Login' or 'Self Registration'
     * @param mappingJson JSON object of camelCase mapping keys, including developerName and masterLabel
     */
    @AuraEnabled
    public static DeployResult saveMapping(String componentType, String mappingJson) {
        try {
            assertInternalUser();
            String resolvedType = resolveComponentType(componentType);
            Map<String, Object> mapping = parseJsonObject(mappingJson, 'Field mapping');
            validateMapping(mapping);

            String developerName = convertToString(mapping.get('developerName'));
            String masterLabel = convertToString(mapping.get('masterLabel'));
            String metadataType = mappingTypeName(resolvedType);

            Metadata.CustomMetadata record = buildCustomMetadata(metadataType, developerName, masterLabel, mapping, MAPPING_FIELD_MAP, BOOLEAN_MAPPING_FIELDS, NUMBER_MAPPING_FIELDS);
            return enqueueDeployment(new List<Metadata.CustomMetadata>{ record });
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (AuraHandledException ex) {
            throw ex;
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to save the field mapping. ' + ex.getMessage());
        }
    }

    /**
     * @description Switches Login and optionally Self Registration between password and passwordless modes.
     * Updates Enable Passwordless Login / Passwordless Method and activates or deactivates the standard
     * mapping records that belong to each mode. Passwordless Self Registration also stores the site member profile.
     * @param componentType 'Login' or 'Self Registration'. Ignored when optionsJson.applyToBoth is true.
     * @param mode password | passwordless-email | passwordless-sms
     * @param optionsJson optional JSON with applyToBoth, passwordlessProfileId and passwordless message fields
     */
    @AuraEnabled
    public static DeployResult switchAuthenticationMode(String componentType, String mode, String optionsJson) {
        try {
            assertInternalUser();
            String resolvedMode = (mode == null) ? '' : mode.trim();
            Map<String, Object> options = String.isBlank(optionsJson) ? new Map<String, Object>() : parseJsonObject(optionsJson, 'Authentication mode options');

            if (!VALID_MODES.contains(resolvedMode)) {
                throw new CmdtConfigurationException('Choose Password, Passwordless (Email) or Passwordless (SMS).');
            }

            Boolean passwordless = resolvedMode != MODE_PASSWORD;
            String passwordlessMethod = (resolvedMode == MODE_PASSWORDLESS_SMS) ? 'SMS' : 'Email';
            Boolean smsMode = resolvedMode == MODE_PASSWORDLESS_SMS;
            Boolean applyToBoth = SiteUtilities.convertToBoolean(options.get('applyToBoth'));

            if (smsMode && SiteUtilities.checkSMSLicence() == 0) {
                throw new CmdtConfigurationException('SMS passwordless login requires the Identity Verification Credits licence. Enable the licence or choose Email.');
            }

            List<String> componentTypes = new List<String>();
            if (applyToBoth) {
                componentTypes.add(LOGIN_COMPONENT_NAME);
                componentTypes.add(SELF_REG_COMPONENT_NAME);
            }
            else {
                componentTypes.add(resolveComponentType(componentType));
            }

            Map<String, Object> selfRegSettings = getSettingsMap(SELF_REG_COMPONENT_NAME);
            String passwordlessProfileId = firstNonBlank(
                convertToString(options.get('passwordlessProfileId')),
                convertToString(selfRegSettings.get('passwordlessProfileId'))
            );

            if (passwordless && componentTypes.contains(SELF_REG_COMPONENT_NAME)) {
                try {
                    SiteUtilities.getProfileId(passwordlessProfileId);
                }
                catch (SiteUtilities.ComponentSettingsException ex) {
                    throw new CmdtConfigurationException(ex.getMessage());
                }
            }

            List<Metadata.CustomMetadata> toDeploy = new List<Metadata.CustomMetadata>();
            List<String> warnings = new List<String>();

            for (String resolvedType : componentTypes) {
                addAuthenticationModeChanges(
                    resolvedType,
                    passwordless,
                    smsMode,
                    passwordlessMethod,
                    passwordlessProfileId,
                    options,
                    toDeploy,
                    warnings
                );
            }

            DeployResult result = enqueueDeployment(toDeploy);
            result.warnings = warnings;
            return result;
        }
        catch (CmdtConfigurationException ex) {
            throw new AuraHandledException(ex.getMessage());
        }
        catch (AuraHandledException ex) {
            throw ex;
        }
        catch (Exception ex) {
            throw new AuraHandledException('Unable to switch authentication mode. ' + ex.getMessage());
        }
    }

    private static void addAuthenticationModeChanges(
        String resolvedType,
        Boolean passwordless,
        Boolean smsMode,
        String passwordlessMethod,
        String passwordlessProfileId,
        Map<String, Object> options,
        List<Metadata.CustomMetadata> toDeploy,
        List<String> warnings
    ) {
        Map<String, Object> currentSettings = getSettingsMap(resolvedType);
        if (!SiteUtilities.convertToBoolean(currentSettings.get('exists'))) {
            throw new CmdtConfigurationException('No Custom Experience Cloud Setting record was found for ' + resolvedType + '. Save component settings first.');
        }

        Map<String, Object> settingsUpdate = new Map<String, Object>{
            'enablePasswordlessLogin' => passwordless,
            'passwordlessMethod' => passwordlessMethod
        };
        if (resolvedType == SELF_REG_COMPONENT_NAME && String.isNotBlank(passwordlessProfileId)) {
            settingsUpdate.put('passwordlessProfileId', passwordlessProfileId);
        }
        String failedCodeMessage = convertToString(options.get('failedCodeVerificationMessage'));
        if (String.isNotBlank(failedCodeMessage)) {
            settingsUpdate.put('failedCodeVerificationMessage', failedCodeMessage);
        }
        String sendCodeError = convertToString(options.get('portalErrorSendVerificationCode'));
        if (String.isNotBlank(sendCodeError)) {
            settingsUpdate.put('portalErrorSendVerificationCode', sendCodeError);
        }
        toDeploy.add(buildCustomMetadata(
            SETTINGS_METADATA_TYPE,
            convertToString(currentSettings.get('developerName')),
            convertToString(currentSettings.get('masterLabel')),
            settingsUpdate,
            SETTINGS_FIELD_MAP,
            BOOLEAN_SETTINGS_FIELDS,
            new Set<String>()
        ));

        Set<String> expectedPassword = new Set<String>(
            resolvedType == LOGIN_COMPONENT_NAME ? LOGIN_PASSWORD_FIELD_NAMES : SELF_REG_PASSWORD_FIELD_NAMES
        );
        Set<String> expectedPasswordless = new Set<String>(PASSWORDLESS_FIELD_NAMES);
        Set<String> expectedSms = new Set<String>{'MobilePhone', 'countryCode'};
        Set<String> expectedEmail = new Set<String>{'Email'};

        String objectName = mappingObjectApiName(resolvedType);
        String mappingQuery = 'SELECT DeveloperName, MasterLabel, Field_Name__c, Active__c FROM ' + objectName + ' WITH USER_MODE ORDER BY Display_Order__c ASC NULLS LAST';
        List<SObject> mappings = Database.query(mappingQuery);

        for (SObject mapping : mappings) {
            String fieldName = convertToString(mapping.get('Field_Name__c'));
            Boolean currentActive = SiteUtilities.convertToBoolean(mapping.get('Active__c'));
            Boolean nextActive = currentActive;
            Boolean managed = false;

            if (PASSWORD_FIELD_NAMES.contains(fieldName)) {
                nextActive = !passwordless;
                managed = true;
                expectedPassword.remove(fieldName);
            }
            else if (PASSWORDLESS_FIELD_NAMES.contains(fieldName)) {
                nextActive = passwordless;
                managed = true;
                expectedPasswordless.remove(fieldName);
            }
            else if (PASSWORDLESS_SMS_FIELD_NAMES.contains(fieldName)) {
                nextActive = smsMode;
                managed = true;
                expectedSms.remove(fieldName);
            }
            else if (EMAIL_FIELD_NAMES.contains(fieldName)) {
                nextActive = !smsMode;
                managed = true;
                expectedEmail.remove(fieldName);
            }

            if (managed && nextActive != currentActive) {
                Map<String, Object> mappingUpdate = new Map<String, Object>{ 'active' => nextActive };
                toDeploy.add(buildCustomMetadata(
                    mappingTypeName(resolvedType),
                    convertToString(mapping.get('DeveloperName')),
                    convertToString(mapping.get('MasterLabel')),
                    mappingUpdate,
                    MAPPING_FIELD_MAP,
                    BOOLEAN_MAPPING_FIELDS,
                    NUMBER_MAPPING_FIELDS
                ));
            }
        }

        String typeLabel = resolvedType + ': ';
        String passwordFieldLabel = resolvedType == LOGIN_COMPONENT_NAME
            ? 'password-only fields (password)'
            : 'password-only fields (password / confirmPassword)';
        addMissingRecordWarnings(warnings, expectedPassword, typeLabel + passwordFieldLabel);
        addMissingRecordWarnings(warnings, expectedPasswordless, typeLabel + 'passwordless fields (identifier / verificationCode)');
        if (smsMode) {
            addMissingRecordWarnings(warnings, expectedSms, typeLabel + 'SMS fields (MobilePhone / countryCode)');
        }
        if (!smsMode) {
            addMissingRecordWarnings(warnings, expectedEmail, typeLabel + 'the Email field');
        }
    }

    /**
     * @description Builds a Metadata.CustomMetadata record and queues it for deployment. Skipped in Apex tests.
     */
    @TestVisible
    static DeployResult enqueueDeployment(List<Metadata.CustomMetadata> records) {
        if (records == null || records.isEmpty()) {
            throw new CmdtConfigurationException('There is nothing to deploy.');
        }

        lastDeployedRecords = records;

        DeployResult result = new DeployResult();
        result.recordCount = records.size();
        result.message = 'Metadata deployment has been queued. Changes usually appear within a few seconds.';

        if (Test.isRunningTest()) {
            result.jobId = mockDeploymentId;
            return result;
        }

        Metadata.DeployContainer container = new Metadata.DeployContainer();
        for (Metadata.CustomMetadata record : records) {
            container.addMetadata(record);
        }

        result.jobId = Metadata.Operations.enqueueDeployment(container, new CmdtMetadataDeployCallback());
        return result;
    }

    @TestVisible
    static Metadata.CustomMetadata buildCustomMetadata(
        String metadataType,
        String developerName,
        String masterLabel,
        Map<String, Object> values,
        Map<String, String> fieldMap,
        Set<String> booleanKeys,
        Set<String> numberKeys
    ) {
        if (String.isBlank(developerName)) {
            throw new CmdtConfigurationException('A Developer Name is required to deploy this record.');
        }
        if (String.isBlank(masterLabel)) {
            throw new CmdtConfigurationException('A Label is required to deploy this record.');
        }

        Metadata.CustomMetadata record = new Metadata.CustomMetadata();
        record.fullName = metadataType + '.' + developerName;
        record.label = masterLabel;
        record.values = new List<Metadata.CustomMetadataValue>();

        for (String key : fieldMap.keySet()) {
            if (!values.containsKey(key)) {
                continue;
            }

            Object rawValue = values.get(key);
            Metadata.CustomMetadataValue fieldValue = new Metadata.CustomMetadataValue();
            fieldValue.field = fieldMap.get(key);

            if (booleanKeys.contains(key)) {
                fieldValue.value = SiteUtilities.convertToBoolean(rawValue);
            }
            else if (numberKeys.contains(key)) {
                fieldValue.value = toDecimal(rawValue);
            }
            else {
                String stringValue = convertToString(rawValue);
                fieldValue.value = String.isBlank(stringValue) ? null : stringValue;
            }

            record.values.add(fieldValue);
        }

        return record;
    }

    @TestVisible
    static String toDeveloperName(String source) {
        if (String.isBlank(source)) {
            return '';
        }

        String cleaned = source.trim().replaceAll('[^a-zA-Z0-9]+', '_');
        cleaned = cleaned.replaceAll('_+', '_');
        cleaned = cleaned.replaceAll('^_+', '').replaceAll('_+$', '');

        if (String.isBlank(cleaned)) {
            return '';
        }

        if (!cleaned.substring(0, 1).isAlpha()) {
            cleaned = 'X' + cleaned;
        }

        if (cleaned.length() > 40) {
            cleaned = cleaned.substring(0, 40);
        }

        return cleaned;
    }

    /**
     * @description Streaming channel the LWC subscribes to for deployment results. The object name is
     * described at runtime so the channel is still correct if the metadata is packaged with a namespace.
     */
    @TestVisible
    static String deployEventChannel() {
        return '/event/' + Experience_Cloud_CMDT_Deploy__e.SObjectType.getDescribe().getName();
    }

    private static void assertInternalUser() {
        if (UserInfo.getUserType() != 'Standard') {
            throw new CmdtConfigurationException('This configuration utility is only available to internal Salesforce users.');
        }
    }

    private static String resolveComponentType(String componentType) {
        if (componentType == LOGIN_COMPONENT_NAME || componentType == SELF_REG_COMPONENT_NAME) {
            return componentType;
        }
        throw new CmdtConfigurationException('Component type must be Login or Self Registration.');
    }

    private static String mappingTypeName(String componentType) {
        return componentType == LOGIN_COMPONENT_NAME ? LOGIN_MAPPING_TYPE : REGISTRATION_MAPPING_TYPE;
    }

    private static String mappingObjectApiName(String componentType) {
        return mappingTypeName(componentType) + '__mdt';
    }

    private static Map<String, Object> parseJsonObject(String jsonValue, String label) {
        if (String.isBlank(jsonValue)) {
            throw new CmdtConfigurationException(label + ' are required.');
        }

        Object parsed = JSON.deserializeUntyped(jsonValue);
        if (!(parsed instanceof Map<String, Object>)) {
            throw new CmdtConfigurationException(label + ' must be a JSON object.');
        }
        return (Map<String, Object>) parsed;
    }

    private static Map<String, Object> getSettingsMap(String componentType) {
        List<Custom_Experience_Cloud_Setting__mdt> settings = [
            SELECT DeveloperName, MasterLabel, Type__c, Enable__c, Button_Label__c, Button_Waiting_Message__c,
                   Button_Awaiting_Code_Message__c, Portal_Redirect__c, Enable_Passwordless_Login__c, Passwordless_Method__c,
                   Passwordless_Profile_Id__c, Failed_Code_Verification_Message__c, Portal_Error_Send_Verification_Code__c,
                   Block_User_Error_Message__c, Incorrect_User_Credentials_Error__c, User_Locked_Out_Error_Message__c,
                   Custom_Query__c, Access_Level_Mode__c, Send_Email_Confirmation__c, Password_Match_Error__c,
                   Username_Taken_Message__c, No_Record_Found_Error__c, Multiple_Records_Found_Error__c, Error_On_Create__c,
                   Portal_Login_Error__c, Portal_Registration_Error__c, Portal_Registration_User_Exists__c,
                   Create_Not_Found__c, Object_Create_Type__c, Person_Account_Record_Type__c, Account_Id__c
            FROM Custom_Experience_Cloud_Setting__mdt
            WHERE Type__c = :componentType
            WITH USER_MODE
            LIMIT 1
        ];

        Map<String, Object> result = new Map<String, Object>();
        if (settings.isEmpty()) {
            result.put('exists', false);
            result.put('developerName', componentType == LOGIN_COMPONENT_NAME ? DEFAULT_LOGIN_SETTINGS_DEV_NAME : DEFAULT_SELF_REG_SETTINGS_DEV_NAME);
            result.put('masterLabel', componentType == LOGIN_COMPONENT_NAME ? 'Login Settings' : 'Self Registration Settings');
            result.put('type', componentType);
            result.put('loggingEnabled', false);
            result.put('enablePasswordlessLogin', false);
            result.put('passwordlessMethod', 'Email');
            result.put('sendEmailConfirmation', false);
            result.put('createNotFound', false);
            result.put('portalRedirect', '/');
            return result;
        }

        Custom_Experience_Cloud_Setting__mdt setting = settings[0];
        result.put('exists', true);
        result.put('developerName', setting.DeveloperName);
        result.put('masterLabel', setting.MasterLabel);
        result.put('type', setting.Type__c);
        result.put('loggingEnabled', setting.Enable__c);
        result.put('buttonLabel', setting.Button_Label__c);
        result.put('buttonWaitingMessage', setting.Button_Waiting_Message__c);
        result.put('buttonAwaitingCodeMessage', setting.Button_Awaiting_Code_Message__c);
        result.put('portalRedirect', setting.Portal_Redirect__c);
        result.put('enablePasswordlessLogin', setting.Enable_Passwordless_Login__c);
        result.put('passwordlessMethod', setting.Passwordless_Method__c);
        result.put('passwordlessProfileId', setting.Passwordless_Profile_Id__c);
        result.put('failedCodeVerificationMessage', setting.Failed_Code_Verification_Message__c);
        result.put('portalErrorSendVerificationCode', setting.Portal_Error_Send_Verification_Code__c);
        result.put('blockUserErrorMessage', setting.Block_User_Error_Message__c);
        result.put('incorrectUserCredentialsErrorMessage', setting.Incorrect_User_Credentials_Error__c);
        result.put('userLockedOutErrorMessage', setting.User_Locked_Out_Error_Message__c);
        result.put('customQuery', setting.Custom_Query__c);
        result.put('accessLevelMode', setting.Access_Level_Mode__c);
        result.put('sendEmailConfirmation', setting.Send_Email_Confirmation__c);
        result.put('passwordMatchError', setting.Password_Match_Error__c);
        result.put('usernameTakenMessage', setting.Username_Taken_Message__c);
        result.put('noRecordFoundError', setting.No_Record_Found_Error__c);
        result.put('multipleRecordsFoundError', setting.Multiple_Records_Found_Error__c);
        result.put('errorOnCreate', setting.Error_On_Create__c);
        result.put('portalLoginError', setting.Portal_Login_Error__c);
        result.put('portalRegistrationError', setting.Portal_Registration_Error__c);
        result.put('portalRegistrationUserExists', setting.Portal_Registration_User_Exists__c);
        result.put('createNotFound', setting.Create_Not_Found__c);
        result.put('objectCreateType', setting.Object_Create_Type__c);
        result.put('personAccountRecordTypeId', setting.Person_Account_Record_Type__c);
        result.put('accountId', setting.Account_Id__c);
        return result;
    }

    private static List<Map<String, Object>> getMappingMaps(String componentType) {
        String objectName = mappingObjectApiName(componentType);
        String query = 'SELECT Id, DeveloperName, MasterLabel, ' + String.join(MAPPING_CUSTOM_FIELDS, ', ') +
            ' FROM ' + objectName + ' WITH USER_MODE ORDER BY Display_Order__c ASC NULLS LAST, MasterLabel ASC';
        List<SObject> records = Database.query(query);
        List<Map<String, Object>> mappings = new List<Map<String, Object>>();

        for (SObject record : records) {
            Map<String, Object> mapping = new Map<String, Object>();
            mapping.put('id', record.Id);
            mapping.put('developerName', record.get('DeveloperName'));
            mapping.put('masterLabel', record.get('MasterLabel'));
            mapping.put('active', record.get('Active__c'));
            mapping.put('portalApiName', record.get('Portal_API_Name__c'));
            mapping.put('displayOrder', record.get('Display_Order__c'));
            mapping.put('fieldType', record.get('Field_Type__c'));
            mapping.put('fieldName', record.get('Field_Name__c'));
            mapping.put('fieldLabel', record.get('Field_Label__c'));
            mapping.put('fieldClass', record.get('Field_Class__c'));
            mapping.put('minimumValue', record.get('Minimum_Value__c'));
            mapping.put('fieldUnderMinimumRangeMessage', record.get('Field_Under_Minimum_Range_Message__c'));
            mapping.put('maximumValue', record.get('Maximum_Value__c'));
            mapping.put('fieldOverMaximumRangeMessage', record.get('Field_Over_Max_Range_Message__c'));
            mapping.put('fieldMinLength', record.get('Field_Min_Length__c'));
            mapping.put('fieldMessageTooShort', record.get('Field_Message_Too_Short__c'));
            mapping.put('fieldMaxLength', record.get('Field_Max_Length__c'));
            mapping.put('fieldLabelVariant', record.get('Field_Label_Variant__c'));
            mapping.put('fieldDateStyle', record.get('Field_Date_Style__c'));
            mapping.put('fieldShowIcon', record.get('Field_Show_Icon__c'));
            mapping.put('fieldIconName', record.get('Field_Icon_Name__c'));
            mapping.put('fieldIconClass', record.get('Field_Icon_Class__c'));
            mapping.put('fieldParentClass', record.get('Field_Parent_Class__c'));
            mapping.put('fieldToggleIconName', record.get('Field_Toggle_Icon_Name__c'));
            mapping.put('fieldToggleType', record.get('Field_Toggle_Type__c'));
            mapping.put('fieldAllowAutoComplete', record.get('Field_Allow_Auto_Complete__c'));
            mapping.put('fieldMessageTooLong', record.get('Field_Message_Too_Long__c'));
            mapping.put('fieldPicklistOptions', record.get('Field_Picklist_Options__c'));
            mapping.put('fieldPlaceholder', record.get('Field_Placeholder__c'));
            mapping.put('fieldMessage', record.get('Field_Message__c'));
            mapping.put('fieldValidationRegex', record.get('Field_Validation_REGEX__c'));
            mapping.put('fieldRequired', record.get('Field_Required__c'));
            mapping.put('fieldRequiredMessage', record.get('Field_Required_Message__c'));
            mapping.put('fieldHelpText', record.get('Field_Help_Text__c'));
            String fieldName = convertToString(record.get('Field_Name__c'));
            mapping.put('modeCategory', describeModeCategory(fieldName));
            mapping.put('personAccountField', isPersonAccountField(fieldName));
            mapping.put('readOnly', PASSWORDLESS_FIELD_NAMES.contains(fieldName));
            mappings.add(mapping);
        }

        return mappings;
    }

    private static String describeModeCategory(String fieldName) {
        if (PASSWORD_FIELD_NAMES.contains(fieldName)) {
            return 'Password';
        }
        if (PASSWORDLESS_FIELD_NAMES.contains(fieldName)) {
            return 'Passwordless (hidden)';
        }
        if (PASSWORDLESS_SMS_FIELD_NAMES.contains(fieldName)) {
            return 'Passwordless SMS';
        }
        if (EMAIL_FIELD_NAMES.contains(fieldName)) {
            return 'Password / Passwordless Email';
        }
        return 'Always available';
    }

    /**
     * @description Person Account fields (PersonEmail, PersonMobilePhone, PersonMailingCity, and similar)
     * are packaged for orgs that use Person Accounts. They are unused in Business Account / Contact mode.
     */
    @TestVisible
    static Boolean isPersonAccountField(String fieldName) {
        return String.isNotBlank(fieldName) && PERSON_ACCOUNT_FIELD_PATTERN.matcher(fieldName).matches();
    }

    private static String deriveAuthenticationMode(Map<String, Object> settings) {
        if (settings == null || settings.isEmpty()) {
            return MODE_PASSWORD;
        }
        if (!SiteUtilities.convertToBoolean(settings.get('enablePasswordlessLogin'))) {
            return MODE_PASSWORD;
        }
        return convertToString(settings.get('passwordlessMethod')) == 'SMS' ? MODE_PASSWORDLESS_SMS : MODE_PASSWORDLESS_EMAIL;
    }

    private static void validateComponentSettings(String componentType, Map<String, Object> settings) {
        if (convertToString(settings.get('passwordlessMethod')) == 'SMS' && SiteUtilities.checkSMSLicence() == 0) {
            throw new CmdtConfigurationException('SMS passwordless login requires the Identity Verification Credits licence. Enable the licence or choose Email.');
        }

        if (componentType != SELF_REG_COMPONENT_NAME) {
            return;
        }

        Map<String, Object> candidate = new Map<String, Object>(settings);
        candidate.put('objectToQuery', SiteUtilities.getObjectToQuery(convertToString(settings.get('customQuery'))));

        String configurationError = SiteUtilities.validateSelfRegistrationSettings(candidate);
        if (String.isNotBlank(configurationError)) {
            throw new CmdtConfigurationException(configurationError);
        }
    }

    private static void validateMapping(Map<String, Object> mapping) {
        String developerName = convertToString(mapping.get('developerName'));
        if (String.isBlank(developerName)) {
            developerName = toDeveloperName(convertToString(mapping.get('fieldName')));
            mapping.put('developerName', developerName);
        }

        if (String.isBlank(developerName) || !DEVELOPER_NAME_PATTERN.matcher(developerName).matches()) {
            throw new CmdtConfigurationException('Developer Name must start with a letter and contain only letters, numbers and underscores (max 40 characters).');
        }

        String masterLabel = convertToString(mapping.get('masterLabel'));
        if (String.isBlank(masterLabel)) {
            masterLabel = convertToString(mapping.get('fieldLabel'));
            mapping.put('masterLabel', masterLabel);
        }
        if (String.isBlank(masterLabel)) {
            throw new CmdtConfigurationException('A Label is required for the mapping.');
        }

        if (String.isBlank(convertToString(mapping.get('fieldName')))) {
            throw new CmdtConfigurationException('Field API Name is required.');
        }
        if (String.isBlank(convertToString(mapping.get('fieldType')))) {
            throw new CmdtConfigurationException('Field Type is required.');
        }
        if (String.isBlank(convertToString(mapping.get('portalApiName')))) {
            throw new CmdtConfigurationException('Portal API Name is required. Use ALL to show the field on every site.');
        }
        if (toDecimal(mapping.get('displayOrder')) == null) {
            throw new CmdtConfigurationException('Display Order is required.');
        }

        String variant = convertToString(mapping.get('fieldLabelVariant'));
        String fieldLabel = convertToString(mapping.get('fieldLabel'));
        if (variant != 'label-hidden' && String.isBlank(fieldLabel)) {
            throw new CmdtConfigurationException('A Field Label is required unless Field Label Variant is label-hidden.');
        }
        if (variant == 'label-hidden' && String.isNotBlank(fieldLabel)) {
            throw new CmdtConfigurationException('Leave Field Label blank when Field Label Variant is label-hidden. Use Field Placeholder instead.');
        }

        if (SiteUtilities.convertToBoolean(mapping.get('fieldRequired')) && String.isBlank(convertToString(mapping.get('fieldRequiredMessage')))) {
            throw new CmdtConfigurationException('Field Required Message is required when the field is required.');
        }
        if (String.isNotBlank(convertToString(mapping.get('fieldValidationRegex'))) && String.isBlank(convertToString(mapping.get('fieldMessage')))) {
            throw new CmdtConfigurationException('Field Regex Message is required when Field Validation REGEX is set.');
        }
        if (convertToString(mapping.get('fieldType')) == 'date' && String.isBlank(convertToString(mapping.get('fieldDateStyle')))) {
            throw new CmdtConfigurationException('Date Style is required for date fields.');
        }
        if (toDecimal(mapping.get('fieldMinLength')) != null && String.isBlank(convertToString(mapping.get('fieldMessageTooShort')))) {
            throw new CmdtConfigurationException('Field Too Short Message is required when Field Min Characters is set.');
        }

        String fieldType = convertToString(mapping.get('fieldType'));
        Boolean rangeType = fieldType == 'number' || fieldType == 'date' || fieldType == 'datetime' || fieldType == 'time';
        if (rangeType && String.isNotBlank(convertToString(mapping.get('minimumValue'))) && String.isBlank(convertToString(mapping.get('fieldUnderMinimumRangeMessage')))) {
            throw new CmdtConfigurationException('Field Under Minimum Range Message is required when Minimum Value is set.');
        }
        if (rangeType && String.isNotBlank(convertToString(mapping.get('maximumValue'))) && String.isBlank(convertToString(mapping.get('fieldOverMaximumRangeMessage')))) {
            throw new CmdtConfigurationException('Field Over Max Range Message is required when Maximum Value is set.');
        }

        if (fieldType == 'picklist') {
            String picklistOptions = convertToString(mapping.get('fieldPicklistOptions'));
            if (String.isNotBlank(picklistOptions)) {
                try {
                    Object parsed = JSON.deserializeUntyped(picklistOptions);
                    if (!(parsed instanceof List<Object>)) {
                        throw new CmdtConfigurationException('Picklist Options must be a JSON array of {label, value} objects.');
                    }
                }
                catch (CmdtConfigurationException ex) {
                    throw ex;
                }
                catch (Exception ex) {
                    throw new CmdtConfigurationException('Picklist Options must be valid JSON. Example: [{"label":"Option 1","value":"opt1"}]');
                }
            }
        }
    }

    private static String resolveSettingsDeveloperName(String componentType, Map<String, Object> settings) {
        String developerName = convertToString(settings.get('developerName'));
        if (String.isNotBlank(developerName)) {
            return developerName;
        }
        return componentType == LOGIN_COMPONENT_NAME ? DEFAULT_LOGIN_SETTINGS_DEV_NAME : DEFAULT_SELF_REG_SETTINGS_DEV_NAME;
    }

    private static List<Map<String, String>> describePicklist(Schema.SObjectField field) {
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                options.add(new Map<String, String>{
                    'label' => entry.getLabel(),
                    'value' => entry.getValue()
                });
            }
        }
        return options;
    }

    /**
     * @description One option per Experience Cloud site (Network). Salesforce creates two Site records
     * for each experience (for example MySite and MySite1); only the Experience Cloud site is returned.
     */
    private static List<Map<String, String>> getSiteOptions() {
        Map<String, Site> preferredSiteByPrefix = new Map<String, Site>();
        try {
            for (Site siteRecord : [
                SELECT Name, MasterLabel, UrlPathPrefix, SiteType
                FROM Site
                WHERE Status = 'Active'
                WITH USER_MODE
                ORDER BY Name
            ]) {
                String prefix = siteRecord.UrlPathPrefix == null ? '' : siteRecord.UrlPathPrefix;
                Site currentPreferred = preferredSiteByPrefix.get(prefix);
                if (currentPreferred == null || siteRank(siteRecord) < siteRank(currentPreferred)) {
                    preferredSiteByPrefix.put(prefix, siteRecord);
                }
            }
        }
        catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'Unable to load Site names for the configuration utility: ' + ex.getMessage());
        }

        List<Map<String, String>> options = new List<Map<String, String>>();
        try {
            for (Network networkRecord : [SELECT Id, Name, UrlPathPrefix FROM Network WITH USER_MODE ORDER BY Name]) {
                String prefix = networkRecord.UrlPathPrefix == null ? '' : networkRecord.UrlPathPrefix;
                Site matchedSite = preferredSiteByPrefix.get(prefix);
                String siteName = matchedSite != null ? matchedSite.Name : '';
                options.add(new Map<String, String>{
                    'label' => networkRecord.Name,
                    'value' => String.isNotBlank(siteName) ? siteName : networkRecord.Name,
                    'networkId' => String.valueOf(networkRecord.Id)
                });
            }
        }
        catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'Unable to load Networks for the configuration utility: ' + ex.getMessage());
        }

        return options;
    }

    /**
     * @description Experience Cloud sites rank ahead of the extra Salesforce Site record created for the same domain.
     */
    private static Integer siteRank(Site siteRecord) {
        String siteType = siteRecord.SiteType;
        if (siteType == 'ChatterNetworkPicasso') {
            return 0;
        }
        if (siteType == 'ChatterNetwork') {
            return 1;
        }
        String name = siteRecord.Name == null ? '' : siteRecord.Name;
        if (name.endsWith('1')) {
            return 4;
        }
        return 2;
    }

    private static List<Map<String, String>> getPortalApiNameOptions() {
        List<Map<String, String>> options = new List<Map<String, String>>();
        options.add(new Map<String, String>{ 'label' => 'ALL (every site)', 'value' => 'ALL' });
        options.addAll(getSiteOptions());
        return options;
    }

    /**
     * @description Community-licence profiles assigned as members of the given Experience Cloud network.
     */
    @TestVisible
    static List<Map<String, String>> queryMemberProfilesForSite(String networkId) {
        List<Map<String, String>> options = new List<Map<String, String>>();
        if (String.isBlank(networkId)) {
            return options;
        }

        Set<Id> profileIds = new Set<Id>();
        for (NetworkMemberGroup memberGroup : [
            SELECT ParentId
            FROM NetworkMemberGroup
            WHERE NetworkId = :networkId
            AND AssignmentStatus = 'Added'
            WITH USER_MODE
        ]) {
            profileIds.add(memberGroup.ParentId);
        }

        if (profileIds.isEmpty()) {
            return options;
        }

        for (Profile profileRecord : [
            SELECT Id, Name, UserType, UserLicense.Name
            FROM Profile
            WHERE Id IN :profileIds
            AND UserType IN :COMMUNITY_PROFILE_USER_TYPES
            WITH USER_MODE
            ORDER BY Name
        ]) {
            String licenseName = profileRecord.UserLicense != null ? profileRecord.UserLicense.Name : profileRecord.UserType;
            options.add(new Map<String, String>{
                'label' => profileRecord.Name + ' (' + licenseName + ')',
                'value' => profileRecord.Name
            });
        }

        return options;
    }

    private static List<Map<String, String>> getPersonAccountRecordTypeOptions() {
        List<Map<String, String>> options = new List<Map<String, String>>();
        try {
            String jsonResult = SiteUtilities.getPersonAccountRecordTypes('Account');
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(jsonResult);
            List<Object> recordTypes = (List<Object>) parsed.get('recordTypes');
            if (recordTypes != null) {
                for (Object recordTypeObj : recordTypes) {
                    Map<String, Object> recordType = (Map<String, Object>) recordTypeObj;
                    options.add(new Map<String, String>{
                        'label' => convertToString(recordType.get('label')),
                        'value' => convertToString(recordType.get('value'))
                    });
                }
            }
        }
        catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'Unable to load Account record types: ' + ex.getMessage());
        }
        return options;
    }

    private static void addMissingRecordWarnings(List<String> warnings, Set<String> remaining, String description) {
        if (!remaining.isEmpty()) {
            warnings.add('No mapping records were found for ' + description + ': ' + String.join(new List<String>(remaining), ', ') + '. Create them if this mode needs those fields.');
        }
    }

    private static String convertToString(Object valueToConvert) {
        return valueToConvert == null ? '' : String.valueOf(valueToConvert).trim();
    }

    private static String firstNonBlank(String firstValue, String secondValue) {
        return String.isNotBlank(firstValue) ? firstValue : secondValue;
    }

    private static Decimal toDecimal(Object valueToConvert) {
        if (valueToConvert == null) {
            return null;
        }
        String asString = String.valueOf(valueToConvert).trim();
        if (String.isBlank(asString)) {
            return null;
        }
        try {
            return Decimal.valueOf(asString);
        }
        catch (Exception ex) {
            throw new CmdtConfigurationException('"' + asString + '" is not a valid number.');
        }
    }
}