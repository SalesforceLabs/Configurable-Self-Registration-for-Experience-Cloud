/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 02/09/2026
 * PURPOSE        : Self Registration LWC for Experience Builder pages.
 * SPECIAL NOTES  : Replaces customSelfRegistrationCPropEditor. Every setting is read from the "Self Registration
 *                  Logging" record of the Custom Experience Cloud Setting metadata type, so this component
 *                  exposes no Experience Builder properties.
 *****************************************************************************************************/

import {LightningElement, track, wire} from 'lwc';
import {CurrentPageReference} from 'lightning/navigation';
import registerUser from '@salesforce/apex/SiteRegistrationController.registerUser';
import checkEmailDomain from '@salesforce/apex/SiteRegistrationController.checkEmailDomain';
import verifyUser from '@salesforce/apex/SiteUtilities.verifyUser';
import getCustomConfiguration from '@salesforce/apex/SiteUtilities.getCustomConfiguration';
import getDisplaySettings from '@salesforce/apex/SiteUtilities.getDisplaySettings';

//TODO: Setting the experience Id is required for Dynamic Branding. However, the Site.setExperienceId method doesn't appear to be working properly. 
//The browser cookie does not get updated when the expid parameter changes, causing inconsistent behaviour.
//import setExperienceId from '@salesforce/apex/SiteUtilities.setExperienceId';

const COMPONENT_NAME = 'Self Registration';

export default class CustomSelfRegistrationCmdt extends LightningElement {

    displaySettings = {}; //Button labels and the password match message, loaded from the Self Registration Logging record.

    results = null; //Results for custom configuration search
    emailDomainFieldNames = new Set(); //Field API Names whose mapping has Validate Email Domain ticked. Only these are checked against the email domain validator.
    @track formInputs = {}; //Form values submitted.

    buttonLabel;
    isButtonDisabled = false;
    showSpinner = false;
    anyServerError = false;
    showComponentError = false;
    componentErrorMessage = null;
    serverErrorMessage = null;

    get formLayoutClass() {
        return this.showSpinner ? 'form-layout slds-is-relative is-loading' : 'form-layout slds-is-relative';
    }

    //Get the URL Parameters so we can pass any predefined values through to the form and pre-set values.
    currentPageReference = null;
    urlParameters = null;
    showVerificationCode = false;
    registerResults;
    parsedRegisterResults;
    pageUrl;

    toggleFieldTypeAndIcon(event) {
        const icon = event.currentTarget;
        const showingStartingState = icon.iconName === icon.dataset.startingicon;
        icon.iconName = showingStartingState ? icon.dataset.toggleicon : icon.dataset.startingicon;
        icon.alternativeText = this._getFieldIconAlternativeText(icon.dataset.fieldLabel, !showingStartingState);
        icon.title = icon.alternativeText;

        const fieldType = showingStartingState ? icon.dataset.toggletype : icon.dataset.startingtype;
        const input = icon.parentNode.querySelector('lightning-input');
        if(input) {
            input.type = fieldType;
        }
    }

    @wire(CurrentPageReference)
    getStateParameters(currentPageReference) {
        if (currentPageReference) {
            this.urlParameters = currentPageReference.state;

            //TODO: Set the Experience Id for driving dynamic branding.
            /*if(currentPageReference.state.expid) {
                setExperienceId({expId: currentPageReference.state.expid}).catch(error=>{
                    console.log('There was a problem setting the site experience id: ' , error);
                    this._setServerError('Unable to set the Site Experience Id. Please try again later.'); 
                })
            }*/
        }
    }

    renderedCallback() {
        //Add keypress "enter" listener to the last element on the page to allow for submitting the form with the keyboard
        if(!this._enterBound) {
            const lastInput = this.template.querySelector('lightning-input[data-last=true]');
            if(lastInput) {
                this._enterBound = true;
                lastInput.addEventListener("keydown", (e) => {this.handleEnter(e)});
            }
        }

        //Add keypress "enter" listener to the verification code field to allow for submitting the form with the keyboard, this is the last field when in passwordless mode.
        if(!this._verificationEnterBound) {
            const verificationInput = this.template.querySelector('lightning-input[data-id=verificationCode]');
            if(verificationInput) {
                this._verificationEnterBound = true;
                verificationInput.addEventListener("keydown", (e) => {this.handleEnter(e)});
            }
        }

        //Dispatch a change event on the Id field so it is submitted back to Salesforce.
        if(this.template.querySelector('lightning-input[data-id=identifier')) {
            this.template.querySelector('lightning-input[data-id=identifier]').dispatchEvent(new Event("change"));
        }
    }

    connectedCallback() {

        this.showSpinner = true; //Show the spinner while the component is loading.

        //Button labels and the password match message come from the settings record. Only these display values are exposed to the browser;
        //the custom query and the other matching settings stay server side and are validated by Apex.
        getDisplaySettings({componentName: COMPONENT_NAME}).then(result=>{
            this.displaySettings = JSON.parse(result);
            this.handleSubmit(false, this.displaySettings.buttonLabel, false);
        }).catch(error=>{
            this._setComponentError(true, error.body ? error.body.message : 'There was a problem loading the registration form. Please try again later.');
        })

        //Gets the customisation records from Custom Metadata. Includes standard/custom fields based on configuration.
        //Also validates the Self Registration Logging record server side, so a missing or invalid configuration surfaces here.
        getCustomConfiguration({urlParams: JSON.stringify(this.urlParameters), componentName: COMPONENT_NAME}).then(result=>{
            const fields = JSON.parse(result);
            this._prepareFieldIcons(fields);
            this.results = fields;
            this.emailDomainFieldNames = new Set(fields.filter(field => field.validateEmailDomain).map(field => field.fieldName));
            for (let i = 0; i < this.results.length; i++) {  //Ensure that all fields are submitted, even if there are blank values.
                this.formInputs[this.results[i].fieldName] = this.results[i].fieldType == 'checkbox' ? this.results[i].fieldChecked : this.results[i].fieldValue;
            }
        }).catch(error=>{
            this._setComponentError(true, error.body ? error.body.message : 'There was a problem loading the registration form. Please try again later.');
        })
    }

    comparePasswordValues(sourceInput, inputToCompare) {
        if(sourceInput.target.value !== inputToCompare.value){
            sourceInput.target.setCustomValidity(this.displaySettings.passwordMatchError);
            inputToCompare.setCustomValidity(this.displaySettings.passwordMatchError);
        } else {
            sourceInput.target.setCustomValidity('');
            inputToCompare.setCustomValidity('');
        }
        sourceInput.target.reportValidity();
        inputToCompare.reportValidity('');
    }

    //NOTE: Validate the form inputs to make sure all validation requirements are met.
    //Excludes hidden fields from this to prevent an issue with form submission.
    _areAllInputFieldsValid() {
        return [
            ...this.template.querySelectorAll('lightning-input:not(.slds-hide)'),
        ].reduce((validSoFar, inputCmp) => {
            inputCmp.reportValidity();
            return validSoFar && inputCmp.checkValidity();
        }, true);
    }

    _resetServerError() {
        this.anyServerError = false;
        this.serverErrorMessage = null;
    }

    _setServerError(errorMessage){
        this.anyServerError = true;
        this.serverErrorMessage = errorMessage;
    }

    _setComponentError(showError, message){
        this.showComponentError = showError;
        this.componentErrorMessage = message;
    }

    handleOnChange(event) {
        this.formInputs[event.target.name] = event.target.type === 'checkbox' ? event.target.checked : event.target.value.trim();
    }

    handleOnBlur(event) {
        //Password validation to compare Password > Confirm Password to make sure they match, otherwise display an error.
        if(event.target.className.includes('passwordCmp') || event.target.className.includes('confirmPasswordCmp')) {
            let passwordCmp = this.template.querySelector('.passwordCmp');
            let confirmPasswordCmp = this.template.querySelector('.confirmPasswordCmp');

            //Only validate if both fields are populated
            if(passwordCmp.value != null && passwordCmp.value != '' && confirmPasswordCmp.value != null && confirmPasswordCmp.value != '') {
                if(passwordCmp.value !== confirmPasswordCmp.value){
                    passwordCmp.setCustomValidity(this.displaySettings.passwordMatchError);
                    confirmPasswordCmp.setCustomValidity(this.displaySettings.passwordMatchError);
                } else {
                    passwordCmp.setCustomValidity('');
                    confirmPasswordCmp.setCustomValidity('');
                }
                passwordCmp.reportValidity();
                confirmPasswordCmp.reportValidity();
            }
        }

        this._applyEmailDomainValidity(event.target);
    }

    handleEnter(event){
        if(event.keyCode === 13){
            this.handleSignUpClick(event);
        }
    }

    handleSubmit(spinnerState, buttonText, buttonState) {
        this.showSpinner = spinnerState;
        this.buttonLabel = buttonText;
        this.isButtonDisabled = buttonState;
    }

    async handleSignUpClick(event) {
        if(this.isButtonDisabled) {
            return;
        }

        this._resetServerError();

        if(this._areAllInputFieldsValid()) {
            this.handleSubmit(true, this.displaySettings.buttonWaitingMessage, true);

            const emailAccepted = await this._rejectDisallowedEmailDomains();
            if(!emailAccepted) {
                this.handleSubmit(false, this.displaySettings.buttonLabel, false);
                event.preventDefault();
                return;
            }

            // Prefer Experience Cloud startURL (or startUrl) so deep links resume after registration; Apex validates and falls back to Portal Redirect.
            const startUrl = this._getStartUrl();

            //Different behaviour for Passwordless vs Password registration.
            //showVerificationCode is only set by the server after a code has been sent, so it alone determines which call to make.
            if(this.showVerificationCode) { //Verify the code received and login.
                verifyUser({formInputs: JSON.stringify(this.formInputs), componentName: COMPONENT_NAME, startUrl: startUrl}).then((result) => {
                    this.registerResults = JSON.parse(result);
                    this.parsedRegisterResults = Object.values(this.registerResults.registerResult);
                    this.pageUrl = this.parsedRegisterResults[0].pageUrl;
                    this._redirectIfSafe(this.pageUrl);
                }).catch((error) => {
                    this.handleSubmit(false, this.displaySettings.buttonAwaitingCodeMessage, false);
                    this._setServerError(error.body.message);
                    event.preventDefault();
                });
            }
            else {
                registerUser({formInputs: JSON.stringify(this.formInputs), startUrl: startUrl}).then((result) => {
                    this.registerResults = JSON.parse(result);
                    this.parsedRegisterResults = Object.values(this.registerResults.registerResult);
                    this.showVerificationCode = this.parsedRegisterResults[0].showVerificationCode;
                    this.pageUrl = this.parsedRegisterResults[0].pageUrl;

                    if(this.showVerificationCode) { //Verification code should have been sent by the configured method - Email or SMS.
                        this.template.querySelector('lightning-input[data-id=identifier').value = this.parsedRegisterResults[0].verificationId; //Dynamically set the value of the Verification Id field.
                        this.template.querySelector('.verificationCode').classList.remove('slds-hide'); //Dynamically show the input to the user by removing the slds-hide class.
                        this.handleSubmit(false, this.displaySettings.buttonAwaitingCodeMessage, false);
                    }
                    else { //Standard username/password registration.
                        this._redirectIfSafe(this.pageUrl);
                    }
                }).catch((error) => {
                    this.handleSubmit(false, this.displaySettings.buttonLabel, false);
                    this._setServerError(error.body.message);
                    event.preventDefault();
                });
            }
        } else {
            this.handleSubmit(false, this.displaySettings.buttonLabel, false);
            event.preventDefault();
        }
    }

    //True when the input's mapping has Validate Email Domain ticked. The mapping decides this, not the field type or name.
    _isValidatedEmailField(input) {
        return Boolean(input && this.emailDomainFieldNames.has(input.dataset.id));
    }

    //Shows the mapping's Regex Message when the configured Apex class rejects the value. Does nothing when no class is configured.
    async _applyEmailDomainValidity(input) {
        if(!this.displaySettings.emailDomainCheckEnabled || !this._isValidatedEmailField(input)) {
            return true;
        }
        if(!input.value) {
            input.setCustomValidity('');
            return true;
        }

        try {
            const message = await checkEmailDomain({emailAddress: input.value, fieldName: input.dataset.id});
            input.setCustomValidity(message || '');
            input.reportValidity();
            return !message;
        }
        catch(error) {
            this._setServerError(error.body ? error.body.message : 'There was a problem validating the email address. Please try again later.');
            return false;
        }
    }

    async _rejectDisallowedEmailDomains() {
        if(!this.displaySettings.emailDomainCheckEnabled) {
            return true;
        }

        const emailInputs = [...this.template.querySelectorAll('lightning-input:not(.slds-hide)')].filter(input => this._isValidatedEmailField(input));
        let accepted = true;
        for(const input of emailInputs) {
            const inputAccepted = await this._applyEmailDomainValidity(input);
            accepted = accepted && inputAccepted;
        }
        return accepted;
    }

    _prepareFieldIcons(fields) {
        fields.forEach(field => {
            const hasDifferentToggleIcon = field.fieldToggleIconName && field.fieldToggleIconName !== field.fieldIconName;
            const hasDifferentToggleType = field.fieldToggleFieldType && field.fieldToggleFieldType !== field.fieldType;
            field.fieldIconIsToggle = Boolean(field.fieldShowIcon && (hasDifferentToggleIcon || hasDifferentToggleType));
            field.fieldIconAlternativeText = this._getFieldIconAlternativeText(field.fieldLabel, true);
        });
    }

    _getFieldIconAlternativeText(fieldLabel, valueIsHidden) {
        const label = fieldLabel || 'value';
        return valueIsHidden ? `Show ${label}` : `Hide ${label}`;
    }

    // Read at submit time so CurrentPageReference has had a chance to populate (same race as form field URL params).
    _getStartUrl() {
        if(!this.urlParameters) {
            return null;
        }
        return this.urlParameters.startURL || this.urlParameters.startUrl || null;
    }

    _isSafeRedirectUrl(url) {
        if(!url || typeof url !== 'string') {
            return false;
        }
        try {
            const parsed = new URL(url, window.location.origin);
            return parsed.protocol === 'https:' && this._allowedOrigins().includes(parsed.origin);
        }
        catch(e) {
            return false;
        }
    }

    //The page origin, plus the site origin from Apex in case the site is served on more than one domain.
    _allowedOrigins() {
        const origins = [window.location.origin];
        try {
            if(this.displaySettings.siteBaseUrl) {
                origins.push(new URL(this.displaySettings.siteBaseUrl).origin);
            }
        }
        catch(e) {
            //Ignore a malformed base URL and fall back to the page origin.
        }
        return origins;
    }

    _redirectIfSafe(url) {
        if(this._isSafeRedirectUrl(url)) {
            window.location.href = url;
            return;
        }
        this.handleSubmit(false, this.displaySettings.buttonLabel, false);
        this._setServerError('There was a problem completing your request. Please try again later.');
    }
}
