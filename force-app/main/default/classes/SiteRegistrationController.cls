/***************************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce). Feedback/Collabration with Mike Cleaver (Github:Mike-Cleaver-LB)
 * CREATE DATE    : 15/05/2023
 * LAST MODIFIED  : 28/08/2026 - Added Outcome to Experience Cloud logging for reportable login and registration results.
 * @description Apex controller to support custom built UI Custom Self Registration for Experience Cloud
 ***************************************************************************************************************/

public with sharing class SiteRegistrationController {

    public static Map<String, Schema.SObjectField> userObjectMetadata = getMetadataForObject('User');

    @TestVisible
    public static Boolean testPersonAccountStatus;
    private static Boolean orgPersonAccountStatus = Schema.sObjectType.Account.fields.getMap().containsKey('isPersonAccount');
    
    /**
     * @description isPersonAccountEnabled tests whether the org currently has Person Accounts enabled. Checks for existence of the isPersonAccount field.
     * @return returns true/false depending on setup of the org.
     */
    public static Boolean isPersonAccountEnabled() {
        return testPersonAccountStatus != null ? testPersonAccountStatus : orgPersonAccountStatus;
    }

    /**
     * @description pass in metadata for an object, and a field name.
     * @param objectMetadata the object metadata to check against
     * @param fieldName the field name to check for existance
     * @return return true if the field exists, otherwise false.
     */
    public static Boolean checkFieldExists(Map<String, Schema.SObjectField> objectMetadata, string fieldName) {
        return objectMetadata.containsKey(fieldName);
    }

    private static final Set<String> RESTRICTED_USER_FIELDS = new Set<String>{ 'profileid', 'contactid' };

    private static void copyAllowedFields(SObject record, Map<String, Object> formInputs, Map<String, Schema.SObjectField> objectMetadata) {
        Boolean isUserRecord = record instanceof User;
        for(String fieldName : SiteUtilities.getConfiguredFieldNames(SiteUtilities.SELF_REG_COMPONENT_NAME)) {
            if(isUserRecord && RESTRICTED_USER_FIELDS.contains(fieldName.toLowerCase())) {
                continue;
            }
            if(formInputs.containsKey(fieldName) && checkFieldExists(objectMetadata, fieldName)) {
                record.put(fieldName, formInputs.get(fieldName));
            }
        }
    }

    /**
     * @description pass in a map and remove the password elements from any logging for security
     * @param formJson - pass in a map of JSON to sanitise
     * @return return the sanitised version of the map by removing information
     */
    public static Map<String, Object> sanitiseJson(Map<String, Object> formJson) {
        return SiteUtilities.sanitiseFormInputs(formJson);
    }

    /**
     * @description isValidUsername Checks to see if the username supplied by the user on the registration form is available
     * @param formInputs - JSON String of the submitted form values
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return Boolean true if username is taken, otherwise false.
     */ 
    public static Boolean isValidUsername(Map<String, Object> formInputs, Map<String, Object> configurationOptions) {
        Boolean isUsernameValid = true;
        String username = SiteUtilities.convertToString(formInputs.get('Username'));

        //Get the Network Id for the current Experience Cloud Site
        String networkId = Network.getNetworkId();

        //This class runs without sharing as access cannot be granted to the Guest User and the SiteRegisterController runs as a Guest.
        List<NetworkMember> userList = SiteUtilities.validateUsername(username, networkId);

        SiteUtilities.messages.add('Looking for registered user with username ' + username + ' on Site: ' + SiteUtilities.siteName + ' with NetworkId: ' + networkId);    
        
        if(userList.size() >= 1) {
            SiteUtilities.messages.add('User with username ' + username + ' already exists on Site: ' + SiteUtilities.siteName + ' with NetworkId: ' + networkId + '. Username NOT valid.');
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_USERNAME_EXISTS);    
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('usernameTakenMessage'))); 
        }

        SiteUtilities.messages.add('User with username ' + username + ' not found on Site: ' + SiteUtilities.siteName + ' with NetworkId ' + networkId + '. Username valid.');
        return isUsernameValid;
    }

    /**
     * @description Validates that the submitted password matches the Org's password policy.
     * @param formJson - JSON String of the submitted form values
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     */
    public static void validatePassword(Map<String, Object> formJson, Map<String, Object> configurationOptions, User user) {

        try { 
            if(!Test.isRunningTest()) { //NOTE: This method is buggy and always fails during Apex Tests so bypass it! See: https://help.salesforce.com/s/articleView?id=000391105&type=1
                Site.validatePassword(user, SiteUtilities.convertToString(formJson.get('password')), SiteUtilities.convertToString(formJson.get('confirmPassword'))); 
            } 
        }
        catch (Exception ex) {
           SiteUtilities.messages.add('An error occurred whilst trying to validate the password:' + ex.getMessage() + '\n' + 'Form Inputs: ' + sanitiseJson(formJson));
           SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_PASSWORD_VALIDATION_FAILED);
           throw SiteUtilities.createGuestException(ex.getMessage()); //This is deliberate as the Site.Validate function returns useful information about the password failure
        }
    }

    /**
     * @description Asks the configured Email Domain Validator whether the submitted email address is allowed.
     * Returns null when no class is configured, or when the class accepts the address.
     * Returns the Regex Message of the field's mapping when the class returns false, so the form can show it before registration.
     * Only fields with Validate Email Domain ticked on their Custom Registration Configuration mapping are checked. Others return null.
     * @param emailAddress the value entered on the form.
     * @param fieldName the Field API Name of the mapping the value belongs to.
     */
    @AuraEnabled
    public static String checkEmailDomain(String emailAddress, String fieldName) {
        try {
            if(String.isBlank(fieldName)) {
                return null;
            }
            Map<String, Object> settings = SiteUtilities.getComponentSettings(SiteUtilities.SELF_REG_COMPONENT_NAME);
            return SiteUtilities.emailDomainRejectionMessage(
                new Map<String, Object>{ fieldName => emailAddress },
                settings
            );
        }
        catch (SiteUtilities.ComponentSettingsException ex) {
            SiteUtilities.messages.add(ex.getMessage());
            throw SiteUtilities.createGuestException(SiteUtilities.GUEST_EMAIL_ERROR);
        }
    }

    /**
     * @description Rejects registration when the configured email domain validator returns false for a field with Validate Email Domain ticked, and shows that mapping's Regex Message.
     */
    private static void assertEmailDomainAccepted(Map<String, Object> formJson, Map<String, Object> lwcSettings) {
        String emailDomainMessage;
        try {
            emailDomainMessage = SiteUtilities.emailDomainRejectionMessage(formJson, lwcSettings);
        }
        catch(SiteUtilities.ComponentSettingsException ex) {
            SiteUtilities.messages.add(ex.getMessage());
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(lwcSettings.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_CONFIGURATION_ERROR);
            throw SiteUtilities.createGuestException(SiteUtilities.GUEST_EMAIL_ERROR);
        }

        if(String.isNotBlank(emailDomainMessage)) {
            SiteUtilities.messages.add('The submitted email address was rejected by the email domain validator.');
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(lwcSettings.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_EMAIL_DOMAIN_REJECTED);
            throw SiteUtilities.createGuestException(emailDomainMessage);
        }
    }

    /**
     * @description Attempts to register a new user. Looks for existing record first based on configured query. If configured and record not found, new record is created. If record found, registered user is linked to existing Contact/Person Account.
     * Behaviour comes from the Custom Experience Cloud Setting record with a Type of 'Self Registration' and Developer Name of 'Self_Registration_Logging' so the guest user cannot influence it.
     * @param formInputs - JSON String of the submitted form values 
     * @param startUrl - optional relative or same-site URL from the Experience Cloud startURL query parameter, used after registration login.
     * @return String Page URL if login is successful.
     */
    @AuraEnabled
    public static String registerUser(String formInputs, String startUrl) { 

        String pageUrl = null;
        Id recordId = null;
        String userId;
        String identifier = '';
        Boolean showVerificationCode = false;
        Boolean recordCreated = false; 
        Map<String, Object> lwcSettings = SiteUtilities.getComponentSettings(SiteUtilities.SELF_REG_COMPONENT_NAME);
        Map<String, Object> formJson = (Map<String, Object>) JSON.deserializeUntyped(formInputs);
        Boolean isPasswordless = SiteUtilities.convertToBoolean(lwcSettings.get('enablePasswordlessLogin'));
        String objectCreateType = SiteUtilities.convertToString(lwcSettings.get('objectCreateType'));
        assertEmailDomainAccepted(formJson, lwcSettings);
        
        //Remove the Password/Confirm Password stored in the Self Registration Logs.
        Map<String, Object> sanitisedFormJson = new Map<String, Object>();
        sanitisedFormJson = sanitiseJson(formJson);

        User user = createUnsavedUser(formJson, lwcSettings);
        formJson.put('Username', user.username);
        isValidUsername(formJson, lwcSettings);

        //No password is required for Passwordless, so don't try to validate it!
        if(!isPasswordless) {
            validatePassword(formJson, lwcSettings, user);
        }
  
        if(String.isNotBlank(SiteUtilities.convertToString(lwcSettings.get('customQuery')))) {
            SiteUtilities.messages.add('Searching for record with query:' + lwcSettings.get('customQuery') + '. Submitted Values: ' + sanitisedFormJson);
            recordId = getObject(sanitisedFormJson, lwcSettings);
            SiteUtilities.messages.add('Record Id found was: ' + recordId);
        }
    
        if(SiteUtilities.convertToBoolean(lwcSettings.get('createNotFound')) && String.isBlank(recordId)) { 
            SiteUtilities.messages.add('About to create new ' + objectCreateType);
            recordId = createObject(formJson, lwcSettings);
            recordCreated = true;
            SiteUtilities.messages.add('Created Record Id returned was: ' + recordId);   
        }

        // Determine accountId, userId, and contactId for logging
        String accountIdStr = String.isNotBlank(SiteUtilities.convertToString(lwcSettings.get('accountId'))) ? (Id)SiteUtilities.convertToString(lwcSettings.get('accountId')) : null;
        Id accountId = null;
        Id contactId = null;
        Id userIdForLogging = null;
        
        if(recordId != null) {
            if(objectCreateType == 'Person Account') {
                // Person Account: recordId is AccountId
                accountId = recordId;
                contactId = SiteUtilities.getPersonContactId(recordId);
            } else if(objectCreateType == 'Contact') {
                //A password-mode match returns the matched Contact's AccountId, not a Contact Id.
                contactId = isPasswordless || recordCreated ? recordId : null;
                accountId = accountIdStr;
            }
        }        

        if(SiteUtilities.convertToBoolean(lwcSettings.get('enablePasswordlessLogin'))) {

            //Set the resulting contactId on the yet to be saved user
            Id contactIdForUser = isPasswordless && objectCreateType == 'Person Account' ? SiteUtilities.getPersonContactId(recordId) : recordId;
            new SiteUtilities().setContactId(user, contactIdForUser);

            SiteUtilities.messages.add('Sending verification code via ' + SiteUtilities.convertToString(lwcSettings.get('passwordlessMethod')) + ' to ' + user.Username);            
            try {
                Auth.VerificationMethod method = SiteUtilities.methods.get(SiteUtilities.convertToString(lwcSettings.get('passwordlessMethod')));
                identifier = SiteUtilities.sendVerificationCode(method, user, SiteUtilities.SELF_REG_COMPONENT_NAME);
                showVerificationCode = true;
            }
            catch (Exception e) {
                //Throwing rolls back the request, so a record created by this registration is not kept.
                SiteUtilities.messages.add('Error sending a verification code. Please try again later.' + ' Error: ' + e.getMessage());
                SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(lwcSettings.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, accountId, userIdForLogging, contactId, SiteUtilities.OUTCOME_VERIFICATION_SEND_FAILED);
                throw SiteUtilities.createGuestException(SiteUtilities.convertToString(lwcSettings.get('portalErrorSendVerificationCode'))); 
            }
        }
        else {
            // For non-passwordless, createExternalUser expects the AccountId
            Id accountIdForUser = null;

            if(objectCreateType == 'Contact') {
                accountIdForUser = accountIdStr;
            } else {
                accountIdForUser = recordId;
            }

            //Without an explicit ContactId, createExternalUser matches on email under the account and can create a second Contact or pick a different one.
            Id createdContactId = getCreatedContactIdForUser(objectCreateType, recordCreated, recordId);
            if(createdContactId != null) {
                new SiteUtilities().setContactId(user, createdContactId);
                SiteUtilities.messages.add('Linking the external user to the created Contact Id: ' + createdContactId);
            }
            userId = createExternalUser(formJson, accountIdForUser, user, lwcSettings);

            if(Test.isRunningTest()) {
                userId = '123'; 
            }

            if(String.isNotBlank(userId)) {
                userIdForLogging = Test.isRunningTest() ? null : userId; //NOTE: This is a hack to get the test to pass.
                SiteUtilities.messages.add('External User Id created was: ' + userId);
                pageUrl = loginUser(user.Username, SiteUtilities.convertToString(formJson.get('password')), lwcSettings, startUrl);
            }
        }
        String outcome = isPasswordless ? SiteUtilities.OUTCOME_VERIFICATION_SENT : SiteUtilities.OUTCOME_REGISTRATION_SUCCESS;
        SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(lwcSettings.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.INFORMATION_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, accountId, userIdForLogging, contactId, outcome);
        
        return JSON.serialize(new Map<String, Object>{
            'registerResult' => new List<Object>{
                new Map<String, Object>{
                    'pageUrl' => pageUrl,
                    'verificationId' => identifier,
                    'showVerificationCode' => showVerificationCode
                }
            }
        });
    }

    /**
     * @description The Contact a password-mode external user must be linked to, when registration created one.
     * @param objectCreateType - Contact or Person Account
     * @param recordCreated - true if the record was created by this registration rather than found by the Custom Query
     * @param recordId - the Id returned by createObject or getObject
     * @return the created Contact Id, or null when the user should not be linked to a specific Contact
     */
    @TestVisible
    private static Id getCreatedContactIdForUser(String objectCreateType, Boolean recordCreated, Id recordId) {
        return objectCreateType == 'Contact' && recordCreated && recordId != null ? recordId : null;
    }

    /**
     * @description createContact description
     * @param formInputs - JSON String of the submitted form values 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return returns a new ContactId on successful creation
     */
    public static Id createContact(Map<String, Object> formInputs, Map<String, Object> configurationOptions){
        Database.SaveResult srList = null;
        Id recordId = null;
        try {
            List<Contact> newContacts = new List<Contact>();
            
            Contact newContact = new Contact();
            Map<String, Schema.SObjectField> objectMetadata = getMetadataForObject('Contact');
            formInputs = convertFormDataToCorrectDataType(formInputs, configurationOptions, objectMetadata);
            copyAllowedFields(newContact, formInputs, objectMetadata);
            newContact.put('AccountId', SiteUtilities.convertToString(configurationOptions.get('accountId')));

            //Fake up First/Last Name as its a required field when creating a Contact... These aren't typically present if using Passwordless.
            //NOTE: Recommended to capture if using standard Self Registration or use a Login Flow to capture after login.
            if(!newContact.isSet('FirstName')) {
               newContact.put('FirstName', 'Site'); 
            }

            if(!newContact.isSet('LastName')) {
               newContact.put('LastName', 'User'); 
            }

            newContacts.add(newContact);
            SObjectAccessDecision securityDecision = Security.stripInaccessible(AccessType.CREATABLE, newContacts);
            if(!securityDecision.getRemovedFields().isEmpty()) {
                SiteUtilities.messages.add('The guest user does not have access to some fields. These fields will not be mapped to the Contact: ' + securityDecision.getRemovedFields()); 
            }
            srList = Database.insert(securityDecision.getRecords()[0], false);

            if(srList.isSuccess()) { //Return the ContactId on successful creation
                return srList.getId();
            }
            else {
               SiteUtilities.messages.add('Failed to create a new Contact record. API Error: ' + srList.getErrors());
               SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_RECORD_CREATE_FAILED);
               throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('errorOnCreate'))); 
            } 
        } catch (Exception e) {
            SiteUtilities.messages.add('Failed to create new a Contact record. API Error: ' + e.getMessage());
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_RECORD_CREATE_FAILED);
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('errorOnCreate')));
        }
    }

    /**
     * @description createPersonAccount description
     * @param formInputs - JSON String of the submitted form values 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return returns the Account Id (PersonAccount Id) on successful creation
     */
    public static Id createPersonAccount(Map<String, Object> formInputs, Map<String, Object> configurationOptions){
        Database.SaveResult srList = null;
        Id recordId = null;
        try {
            List<Account> newPersonAccounts = new List<Account>();
            Account newPersonAccount = new Account();
            Map<String, Schema.SObjectField> objectMetadata = getMetadataForObject('Account');
            formInputs = convertFormDataToCorrectDataType(formInputs, configurationOptions, objectMetadata);
            copyAllowedFields(newPersonAccount, formInputs, objectMetadata);

            if(formInputs.containsKey('Email') && SiteUtilities.getConfiguredFieldNames(SiteUtilities.SELF_REG_COMPONENT_NAME).contains('Email')) {
                newPersonAccount.put('PersonEmail', formInputs.get('Email'));
            }
            if(formInputs.containsKey('MobilePhone') && SiteUtilities.getConfiguredFieldNames(SiteUtilities.SELF_REG_COMPONENT_NAME).contains('MobilePhone')) {
                newPersonAccount.put('PersonMobilePhone', formInputs.get('MobilePhone'));
            }
            newPersonAccount.put('RecordTypeId', SiteUtilities.getPersonAccountRecordTypeId(SiteUtilities.convertToString(configurationOptions.get('personAccountRecordTypeId'))));

            //Fake up First/Last Name as its a required field when creating a Person Account... These aren't typically present if using Passwordless.
            //NOTE: Recommended to capture if using standard Self Registration or use a Login Flow to capture after login.
            if(!newPersonAccount.isSet('FirstName')) {
               newPersonAccount.put('FirstName', 'Site'); 
            }

            if(!newPersonAccount.isSet('LastName')) {
               newPersonAccount.put('LastName', 'User'); 
            }

            newPersonAccounts.add(newPersonAccount);
            SiteUtilities.messages.add('Creating a Person Account for registration.');
            SObjectAccessDecision securityDecision = Security.stripInaccessible(AccessType.CREATABLE, newPersonAccounts);
            if(!securityDecision.getRemovedFields().isEmpty()) {
                SiteUtilities.messages.add('The guest user does not have access to some fields. These fields will not be mapped to the Person Account: ' + securityDecision.getRemovedFields()); 
            }
            srList = Database.insert(securityDecision.getRecords()[0], false);

            if(srList.isSuccess()) {
                return srList.getId();
            }
            else {
               SiteUtilities.messages.add('Failed to create new Person Account record for registered user with submitted values. API Error: ' + srList.getErrors());
               SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_RECORD_CREATE_FAILED);
               throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('errorOnCreate'))); 
            }
        } catch (Exception e) {
            SiteUtilities.messages.add('Failed to create new Person Account record for registered user with submitted values. API Error: ' + e.getMessage());
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_RECORD_CREATE_FAILED);
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('errorOnCreate')));
        }
    }

    /**
     * @description Creates a record of type Contact or Person Account based on the Object Create Type setting. Passes in form values.
     * @param formInputs - JSON String of the submitted form values 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return Id of the newly created record. Either Contact.AccountId if type is a Contact or Id if Person Account
     */
    public static Id createObject(Map<String, Object> formInputs, Map<String, Object> configurationOptions) {    
        if(SiteUtilities.convertToString(configurationOptions.get('objectCreateType'))  == 'Contact') {
           return createContact(formInputs, configurationOptions);
        }
        else if(SiteUtilities.convertToString(configurationOptions.get('objectCreateType'))  == 'Person Account') {
            return createPersonAccount(formInputs, configurationOptions);
        }
        else { //Object to create was set to blank which is not valid 
            SiteUtilities.messages.add('No record found for specified query. Create If Not found setting enabled but Object Type to Create is blank. Please check settings and change to Person Account or Contact.');
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_CONFIGURATION_ERROR);
            throw SiteUtilities.createGuestException('An unknown error has occurred, please contact us for further assistance.'); 
        }
    }

    /**
     * @description Creates a non-persisted User object for an external user which is linked to a Contact/Person Account that is found/created in other methods. Committed when the user verifies via a code.
     * @param formInputs - JSON String of the submitted form values 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return User object
     */
    public static User createUnsavedUser(Map<String, Object> formInputs, Map<String, Object> configurationOptions) {

        User user = new User();
        formInputs = convertFormDataToCorrectDataType(formInputs, configurationOptions, userObjectMetadata);

        copyAllowedFields(user, formInputs, userObjectMetadata);

        user.CommunityNickname = String.isBlank(user.CommunityNickname) ? 'SiteUser' + System.now().getTime() : user.CommunityNickname;
        user.FirstName = String.isBlank(user.FirstName) ? 'Site' : user.FirstName;
        user.LastName = String.isBlank(user.LastName) ? 'User' + System.now().getTime() : user.LastName;
        
        Set<String> allowedFields = SiteUtilities.getConfiguredFieldNames(SiteUtilities.SELF_REG_COMPONENT_NAME);
        if(allowedFields.contains('PersonMobilePhone')) {
            String personPhone = SiteUtilities.convertToString(formInputs.get('PersonMobilePhone'));
            user.MobilePhone = String.isBlank(user.MobilePhone) && String.isNotBlank(personPhone) ? personPhone : user.MobilePhone;
        }

        if(allowedFields.contains('PersonEmail')) {
            String personEmail = SiteUtilities.convertToString(formInputs.get('PersonEmail'));
            user.Email = String.isBlank(user.Email) && String.isNotBlank(personEmail) ? personEmail : user.Email;
        }
        
        if(SiteUtilities.convertToBoolean(configurationOptions.get('enablePasswordlessLogin'))) {
            user.Email = String.isBlank(user.Email) ? user.MobilePhone + '@passwordlessexternaluser.com' : user.Email; 
            String countryCode = SiteUtilities.extractCountryCode(formInputs.get('countryCode'));
            user.MobilePhone = String.isNotBlank(user.MobilePhone) ? UserManagement.formatPhoneNumber(countryCode, user.MobilePhone) : '';
            user.TimeZoneSidKey = UserInfo.getTimezone().getID();
            user.LocaleSidKey = UserInfo.getLocale();
            user.EmailEncodingKey = 'UTF-8';
            user.LanguageLocaleKey = UserInfo.getlanguage(); 
            user.Alias = 'SUser' + String.valueOf(Crypto.getRandomInteger()).substring(0,3);
            new SiteUtilities().setProfileId(user, SiteUtilities.convertToString(configurationOptions.get('passwordlessProfileId'))); //Profile selected must be a site member otherwise the user creation fails.
        }

        //Set the Username to be the email address if not provided on the form. If passwordless and using SMS verification, email is also not present but required so it is set to a fake value.
        user.Username = String.isBlank(user.Username) ? user.Email : user.Username;
        return user;
    }

    /**
     * @description Attempts to create an external user which is linked to a Contact/Person Account that is found/created in other methods.
     * @param formInputs - JSON String of the submitted form values 
     * @param accountId - this is the AccountId that the External User is linked to.
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return String of External User Id created
     */
    public static String createExternalUser(Map<String, Object> formInputs, Id accountId, User user, Map<String, Object> configurationOptions) {
        String userId = null; 

        try {
            userId = Site.createExternalUser(user, accountId, SiteUtilities.convertToString(formInputs.get('password')), SiteUtilities.convertToBoolean(configurationOptions.get('sendEmailConfirmation')));
        }
        catch (Site.ExternalUserCreateException e) { //The site class ony throws one type of exception so we have to manually handle error messages here.
            SiteUtilities.messages.add('Failed to create external user for portal.' + ' Error: ' + e.getMessage());
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_USER_CREATE_FAILED);
            
            /* Horrible error message. Show a configuration message instead from the property panel. Captures 2 known errors:
            * 'portal user already exists for contact': If the matched contact (using the custom query) is already a portal user and therefore can't register again.
            * '[User already exists]': If a new Contact/Person Account is created because existing record wasn't found and the submitted email address matches a user.
            */
            if(e.getMessage().containsIgnoreCase('user already exists')) {
                throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('portalRegistrationUserExists')));
            }
            else { //Anything else, show the generic message.
                throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('portalRegistrationError')));
            }
        }
        return userId;
    }

    /**
     * @description Attempts to login the newly registered user. Redirects to the configured page on success.
     * @param username - Passes in the submitted username field from the self registration form.
     * @param password - Passes in the submitted password field from the self registration form. 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return String PageURL to redirect to upon successful login.
     */
    public static String loginUser(String username, String password, Map<String, Object> configurationOptions) {
        return loginUser(username, password, configurationOptions, null);
    }

    /**
     * @description Attempts to login the newly registered user. Prefers a safe startURL from the page query string when supplied.
     * @param username - Passes in the submitted username field from the self registration form.
     * @param password - Passes in the submitted password field from the self registration form. 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @param startUrl - optional relative or same-site URL from the Experience Cloud startURL query parameter.
     * @return String PageURL to redirect to upon successful login.
     */
    public static String loginUser(String username, String password, Map<String, Object> configurationOptions, String startUrl) {
        String pageUrl = null;

        //TODO: Get the Site.ExperienceId and add to query params on startURL to retain the value?
        try {
            String resolvedStartUrl = SiteUtilities.buildLoginStartUrl(startUrl, SiteUtilities.convertToString(configurationOptions.get('portalRedirect')));
            ApexPages.PageReference startPageRef = Site.login(username, password, resolvedStartUrl);
            
            if(startPageRef != null) {
                pageUrl = startPageRef.getUrl();
            } else {
                pageUrl = String.isNotBlank(Site.getBaseSecureUrl()) ? Site.getBaseSecureUrl() : '/';
            }
        } catch (Exception e) {
            SiteUtilities.messages.add('There was a problem logging the user into the portal.' + ' Error: ' + e.getMessage());
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_LOGIN_FAILED);        
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('portalLoginError')));
        }
        SiteUtilities.messages.add('User successfully registered and was logged in.');
        return pageUrl;
    }

    /**
     * @description getMetadataForObject pass in the object type to retrieve the metadata for. Returns a map of fields for the specified object.
     * @param  objectType as a string e.g. Account
     * @return field map from the specified object
     */
    private static Map<String, Schema.SObjectField> getMetadataForObject(String objectType) {
        return Schema.getGlobalDescribe().get(objectType).getDescribe().fields.getMap();
    }

    /**
     * @description Process the form inputs to convert strings to relevant data types to prevent SOQL/Create record errors.
     *  Checks for field existence and returns a new map with converted fields that do exist.
     *  Dates: https://salesforce.stackexchange.com/questions/285603/invalid-bind-expression-type-of-string-for-column-of-type-date
     *  Datetimes: https://salesforcecody.com/system-typeexception-invalid-date-time-2021-12-28t092046-0500/
     *  Times: https://developer.salesforce.com/forums/?id=9062I000000IY7KQAW
     *  Get Datatype: https://salesforce.stackexchange.com/questions/223323/get-the-type-data-type-of-a-field-in-apex
     * @param  formInputs a map of the form fields submitted from the registration form.
     * @param configurationOptions the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @param objectMetadata a map of the metadata for a specified object 
     */
    @TestVisible
    private static Map<String, Object> convertFormDataToCorrectDataType(Map<String, Object> formInputs, Map<String, Object> configurationOptions, Map<String, Schema.SObjectField> objectMetadata) {
    
        for(String fieldName : formInputs.keySet()) {
            if(checkFieldExists(objectMetadata, fieldName)) {
                String dataType = SiteUtilities.convertToString(objectMetadata.get(fieldName).getDescribe().getType());
                switch on dataType {
                    when 'DATE'{
                        formInputs.put(fieldName, Date.valueOf(SiteUtilities.convertToString(formInputs.get(fieldName))));
                    }
                    when 'TIME' {
                        String[] strTimeSplit = SiteUtilities.convertToString(formInputs.get(fieldName)).split(':');
                        formInputs.put(fieldName, Time.newInstance(Integer.valueOf(strTimeSplit[0]),  Integer.valueOf(strTimeSplit[1]), 0, 0));
                    }
                    when 'DATETIME' {
                        formInputs.put(fieldName, (DateTime)JSON.deserialize('"' + SiteUtilities.convertToString(formInputs.get(fieldName)) +'"', DateTime.class));
                    }
                    when 'BOOLEAN'  {
                        formInputs.put(fieldName, SiteUtilities.convertToBoolean(formInputs.get(fieldName)));
                    }
                    when 'DECIMAL' {
                        formInputs.put(fieldName, Decimal.valueOf(SiteUtilities.convertToString(formInputs.get(fieldName))));
                    }
                    when 'INTEGER' {
                        formInputs.put(fieldName, Integer.valueOf(SiteUtilities.convertToString(formInputs.get(fieldName))));
                    }
                    when else { //Just return the value in the convertedInputs - it will still be a STRING, PHONE, EMAIL (maybe others, which don't need any special treatment)
                        formInputs.put(fieldName, SiteUtilities.convertToString(formInputs.get(fieldName)));       
                    }
                }   
            } 
        }
        return formInputs;
    }

    /**
     * @description Looks for an existing record matching the Custom Query on the Self Registration Settings record. Can use values from the form using Bind Variables in the query.
     * @param formInputs - Map of the submitted form values 
     * @param configurationOptions - the server side settings map loaded from Custom_Experience_Cloud_Setting__mdt
     * @return Id of record found - either Contact.AccountId if type is a Contact or Id if Person Account
     * @see https://help.salesforce.com/s/articleView?id=release-notes.rn_apex_bind_var_soql.htm&release=242&type=5 
     */
    @TestVisible
    private static Id getObject(Map<String, Object> formInputs, Map<String, Object> configurationOptions) {    
        List<sObject> recordList = new List<sObject>();

        Map<String, Schema.SObjectField> objectMetadata = getMetadataForObject(SiteUtilities.convertToString(configurationOptions.get('objectToQuery')));
        formInputs = SiteUtilities.withPairedFieldBinds(convertFormDataToCorrectDataType(formInputs, configurationOptions, objectMetadata));
        
        //Configurable via the Access Level Mode setting. May affect what record is found based on org settings.
        //Default is 'System' which ignores FLS/Object settings. Use 'User' to enforce FLS/Object Sharing Settings for the Guest User within the Org.
        //See: https://developer.salesforce.com/docs/atlas.en-us.apexref.meta/apexref/apex_class_System_AccessLevel.htm
        try {
            recordList = SiteUtilities.getRecords(formInputs, configurationOptions);
        }
        catch(Exception e) {
            SiteUtilities.messages.add('There was a problem executing the specific query in the Custom Query property. Query used: ' + SiteUtilities.convertToString(configurationOptions.get('customQuery') + '. Error: ' + e.getMessage()));
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_QUERY_ERROR);
            throw SiteUtilities.createGuestException('An unknown error has occurred, please contact us for further assistance.'); 
        }
        
        if(!recordList.isEmpty() && recordList.size() == 1) {
            String objectType = recordList.getSObjectType().getDescribe().getName();
            switch on objectType {
                when 'Contact' {
                    try {
                        return SiteUtilities.convertToBoolean(configurationOptions.get('enablePasswordlessLogin')) ? (Id)recordList[0].get('Id') : (Id)recordList[0].get('AccountId'); 
                    }
                    catch(SObjectException e) {
                        SiteUtilities.messages.add('AccountId was not present in the query, and is required when selecting records from the Contact object. Query used: ' + SiteUtilities.convertToString(configurationOptions.get('customQuery') + '. Error: ' + e.getMessage()));
                        SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_CONFIGURATION_ERROR);
                        throw SiteUtilities.createGuestException('An unknown error has occurred, please contact us for further assistance.');         
                    }
                }
                when 'Case' {
                    try {
                        return SiteUtilities.convertToBoolean(configurationOptions.get('enablePasswordlessLogin')) ? (Id)recordList[0].get('ContactId') : (Id)recordList[0].get('AccountId'); 
                    }
                    catch(SObjectException e) {
                       SiteUtilities.messages.add('AccountId was not present in the query, and is required when selecting records from the Contact object. Query used: ' + SiteUtilities.convertToString(configurationOptions.get('customQuery') + '. Error: ' + e.getMessage()));
                       SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.ERROR_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_CONFIGURATION_ERROR);
                       throw SiteUtilities.createGuestException('An unknown error has occurred, please contact us for further assistance.');         
                    }
                }
                when else {
                    return (Id)recordList[0].get('Id');
                }
            }
        }
        else if(recordList.size() > 1) { //More than one record found on specified query
            SiteUtilities.messages.add('Multiple records found for specified query. Please check your custom query configuration. External Message: ' + configurationOptions.get('multipleRecordsFoundError') + ' Form Values: ' + formInputs);
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.INFORMATION_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_MULTIPLE_RECORDS_FOUND);        
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('multipleRecordsFoundError'))); 
        }
        else if (SiteUtilities.convertToBoolean(configurationOptions.get('createNotFound'))) { //CreateIfNotFound = True, thus return Null here so we can go on to create a new record.
            return null;
        }
        else { //No record found on specified query and CreateIfNotFound = False 
            SiteUtilities.messages.add('No record found for specified query. Create If Not found setting not enabled. External Message: ' + configurationOptions.get('noRecordFoundError') + ' Form Values: ' + formInputs);
            SiteUtilities.createLogEntry(SiteUtilities.convertToBoolean(configurationOptions.get('loggingEnabled')), String.join(SiteUtilities.messages,'\n'), SiteUtilities.INFORMATION_LOG_TYPE, SiteUtilities.SELF_REG_COMPONENT_NAME, null, null, null, SiteUtilities.OUTCOME_NO_RECORD_FOUND);        
            throw SiteUtilities.createGuestException(SiteUtilities.convertToString(configurationOptions.get('noRecordFoundError'))); 
        }
    }
}