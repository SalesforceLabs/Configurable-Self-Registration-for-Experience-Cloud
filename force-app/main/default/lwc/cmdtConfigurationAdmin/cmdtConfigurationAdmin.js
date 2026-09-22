/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Internal Lightning App Page LWC for configuring Custom Metadata used by the
 *                  Login and Self Registration Experience Cloud components.
 *****************************************************************************************************/

import {LightningElement, track} from 'lwc';
import {ShowToastEvent} from 'lightning/platformShowToastEvent';
import {subscribe, unsubscribe, onError} from 'lightning/empApi';
import getAdminContext from '@salesforce/apex/CmdtConfigurationController.getAdminContext';
import getConfiguration from '@salesforce/apex/CmdtConfigurationController.getConfiguration';
import saveComponentSettings from '@salesforce/apex/CmdtConfigurationController.saveComponentSettings';
import saveMapping from '@salesforce/apex/CmdtConfigurationController.saveMapping';
import switchAuthenticationMode from '@salesforce/apex/CmdtConfigurationController.switchAuthenticationMode';
import getMemberProfilesForSite from '@salesforce/apex/CmdtConfigurationController.getMemberProfilesForSite';

const LOGIN = 'Login';
const SELF_REG = 'Self Registration';
const MODE_PASSWORD = 'password';
const MODE_PASSWORDLESS_EMAIL = 'passwordless-email';
const MODE_PASSWORDLESS_SMS = 'passwordless-sms';
const MODEL_PERSON_ACCOUNT = 'Person Account';
const MODEL_CONTACT = 'Contact';
const DEFAULT_PERSON_ACCOUNT_QUERY = 'SELECT Id,PersonEmail FROM Account WHERE PersonEmail = :Email LIMIT 1';
const DEFAULT_CONTACT_QUERY = 'SELECT Id,Email,AccountId FROM Contact WHERE Email = :Email LIMIT 1';
const PACKAGED_CONTACT_QUERY = 'SELECT Id,AccountId FROM Contact WHERE Email = :Email LIMIT 1';
const DEFAULT_DEPLOY_CHANNEL = '/event/Experience_Cloud_CMDT_Deploy__e';
const DEPLOY_TIMEOUT_MS = 60000;
const DEPLOY_STATUS_SUCCEEDED = 'Succeeded';

const MAPPING_ACTIONS = [
    {label: 'Edit', name: 'edit'}
];

const EMPTY_MAPPING = {
    developerName: '',
    masterLabel: '',
    active: true,
    portalApiName: 'ALL',
    displayOrder: 1,
    fieldType: 'text',
    fieldName: '',
    fieldLabel: '',
    fieldClass: '',
    fieldLabelVariant: 'standard',
    fieldDateStyle: 'short',
    fieldPlaceholder: '',
    fieldHelpText: '',
    fieldAllowAutoComplete: false,
    fieldShowIcon: false,
    fieldIconName: '',
    fieldIconClass: '',
    fieldParentClass: '',
    fieldToggleIconName: '',
    fieldToggleType: 'text',
    fieldRequired: false,
    fieldRequiredMessage: '',
    fieldValidationRegex: '',
    fieldMessage: '',
    fieldMinLength: null,
    fieldMessageTooShort: '',
    fieldMaxLength: null,
    fieldMessageTooLong: '',
    minimumValue: '',
    fieldUnderMinimumRangeMessage: '',
    maximumValue: '',
    fieldOverMaximumRangeMessage: '',
    fieldPicklistOptions: ''
};

export default class CmdtConfigurationAdmin extends LightningElement {
    isBusy = true;
    isReady = false;
    errorMessage;
    selectedComponent = LOGIN;
    authenticationMode = MODE_PASSWORD;
    selectedMode = MODE_PASSWORD;
    @track context = {};
    @track settings = {};
    @track mappings = [];
    selfRegState = {settings: {}, mappings: [], authenticationMode: MODE_PASSWORD};
    loginState = {settings: {}, mappings: [], authenticationMode: MODE_PASSWORD};
    @track draftMapping = {...EMPTY_MAPPING};
    showMappingModal = false;
    isNewMapping = false;
    showModeModal = false;
    isLoadingProfiles = false;
    draftSiteNetworkId = '';
    draftProfileId = '';
    draftFailedCodeMessage = '';
    draftSendCodeError = '';
    modesOutOfSync = false;
    @track modeProfileOptions = [];
    activeSettingsSection = ['buttons', 'matching'];
    pendingJobId;
    deploySubscription;
    deployTimeoutId;
    needsInputSync = false;
    registrationModelAutoSwitchedToContact = false;

    mappingColumns = [
        {label: 'Active', fieldName: 'active', type: 'boolean', initialWidth: 90},
        {label: 'Order', fieldName: 'displayOrder', type: 'number', initialWidth: 90},
        {label: 'Label', fieldName: 'masterLabel', type: 'text'},
        {label: 'Field API Name', fieldName: 'fieldName', type: 'text'},
        {label: 'Type', fieldName: 'fieldType', type: 'text', initialWidth: 110},
        {label: 'Required', fieldName: 'fieldRequired', type: 'boolean', initialWidth: 100},
        {label: 'Portal', fieldName: 'portalApiName', type: 'text', initialWidth: 120},
        {type: 'action', typeAttributes: {rowActions: this.getMappingRowActions.bind(this)}}
    ];

    connectedCallback() {
        this.initialise();
    }

    disconnectedCallback() {
        this._clearDeployTimeout();
        this._unsubscribeFromDeployEvents();
    }

    renderedCallback() {
        if (!this.needsInputSync) {
            return;
        }
        this.needsInputSync = false;
        this._syncSettingsInputs();
    }

    async initialise() {
        this.isBusy = true;
        this.errorMessage = null;
        try {
            this.context = await getAdminContext();
            await this._subscribeToDeployEvents();
            const [selfReg, login] = await Promise.all([
                getConfiguration({componentType: SELF_REG}),
                getConfiguration({componentType: LOGIN})
            ]);
            this._storeState(SELF_REG, selfReg);
            this._storeState(LOGIN, login);
            this._applyState(this.selectedComponent);
            this._syncSelectedModeFromSaved();
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to load the configuration utility.');
        } finally {
            this.isBusy = false;
            this.isReady = true;
        }
    }

    async loadConfiguration(componentType) {
        const typeToLoad = componentType || this.selectedComponent;
        const configuration = await getConfiguration({componentType: typeToLoad});
        this._storeState(typeToLoad, configuration);
        if (typeToLoad === this.selectedComponent) {
            this._applyState(typeToLoad);
        }
    }

    _storeState(componentType, configuration) {
        const state = {
            settings: configuration.settings ? {...configuration.settings} : {},
            mappings: (configuration.mappings || []).map((mapping) => ({
                ...mapping,
                rowKey: componentType + ':' + (mapping.id || mapping.developerName)
            })),
            authenticationMode: configuration.authenticationMode || MODE_PASSWORD
        };
        if (componentType === LOGIN) {
            this.loginState = state;
        } else {
            this.selfRegState = state;
        }
    }

    _applyState(componentType) {
        const state = componentType === LOGIN ? this.loginState : this.selfRegState;
        this.settings = {...state.settings};
        this.mappings = [...state.mappings];
        this.authenticationMode = state.authenticationMode;
        if (componentType === SELF_REG) {
            this._alignRegistrationModelWithOrg();
        }
        this.needsInputSync = true;
    }

    // Inputs the user has edited hold their own value, so they keep showing the old text after a reload
    // unless the reloaded settings are pushed back onto them.
    _syncSettingsInputs() {
        this.template.querySelectorAll('.settings-form [data-field]').forEach((control) => {
            const field = control.dataset.field;
            if (!Object.prototype.hasOwnProperty.call(this.settings, field)) {
                return;
            }
            const value = this.settings[field];
            if (control.type === 'checkbox' || control.type === 'toggle') {
                control.checked = value === true || value === 'true';
            } else {
                control.value = value === null || value === undefined ? '' : value;
            }
        });
    }

    _alignRegistrationModelWithOrg() {
        if (!this.personAccountsEnabled) {
            this._ensureContactRegistrationModel();
            return;
        }
        this._ensureDefaultPersonAccountModel();
    }

    _ensureContactRegistrationModel() {
        if (this.settings.objectCreateType === MODEL_CONTACT) {
            this.registrationModelAutoSwitchedToContact = false;
            return;
        }

        const wasPersonAccount = this.settings.objectCreateType === MODEL_PERSON_ACCOUNT;
        const normalisedQuery = this._normaliseQuery(this.settings.customQuery);
        const nextQuery = !normalisedQuery || this._isDefaultPersonAccountQuery(normalisedQuery)
            ? DEFAULT_CONTACT_QUERY
            : this.settings.customQuery;

        this.settings = {
            ...this.settings,
            objectCreateType: MODEL_CONTACT,
            customQuery: nextQuery
        };
        this.registrationModelAutoSwitchedToContact = wasPersonAccount;
    }

    _ensureDefaultPersonAccountModel() {
        this.registrationModelAutoSwitchedToContact = false;
        if (this.settings.objectCreateType === MODEL_PERSON_ACCOUNT || this.settings.objectCreateType === MODEL_CONTACT) {
            return;
        }

        const normalisedQuery = this._normaliseQuery(this.settings.customQuery);
        const nextQuery = !normalisedQuery || this._isDefaultContactQuery(normalisedQuery)
            ? DEFAULT_PERSON_ACCOUNT_QUERY
            : this.settings.customQuery;

        this.settings = {
            ...this.settings,
            objectCreateType: MODEL_PERSON_ACCOUNT,
            customQuery: nextQuery
        };
    }

    _syncSelectedModeFromSaved() {
        const selfRegMode = this.selfRegState.authenticationMode || MODE_PASSWORD;
        const loginMode = this.loginState.authenticationMode || MODE_PASSWORD;
        this.modesOutOfSync = selfRegMode !== loginMode;
        this.selectedMode = selfRegMode;
    }

    get isSelfRegistration() {
        return this.selectedComponent === SELF_REG;
    }

    get isLogin() {
        return this.selectedComponent === LOGIN;
    }

    get componentHeading() {
        return this.isSelfRegistration ? 'Self Registration' : 'Login';
    }

    get selfRegTabClass() {
        return this.isSelfRegistration ? 'slds-tabs_default__item slds-is-active' : 'slds-tabs_default__item';
    }

    get loginTabClass() {
        return this.isLogin ? 'slds-tabs_default__item slds-is-active' : 'slds-tabs_default__item';
    }

    get selfRegTabIndex() {
        return this.isSelfRegistration ? '0' : '-1';
    }

    get loginTabIndex() {
        return this.isLogin ? '0' : '-1';
    }

    get mappingTitle() {
        return this.isNewMapping ? 'New field mapping' : 'Edit field mapping';
    }

    get mappingKeyField() {
        return 'rowKey';
    }

    get hasMappings() {
        return this.visibleMappings.length > 0;
    }

    get visibleMappings() {
        return (this.mappings || []).filter((mapping) => this._isMappingForCurrentMode(mapping));
    }

    get activeModeLabel() {
        switch (this.authenticationMode) {
            case MODE_PASSWORDLESS_EMAIL:
                return 'Passwordless (Email)';
            case MODE_PASSWORDLESS_SMS:
                return 'Passwordless (SMS)';
            default:
                return 'Password';
        }
    }

    get fieldTypeOptions() {
        return this.context.fieldTypes || [];
    }

    get fieldLabelVariantOptions() {
        return this.context.fieldLabelVariants || [];
    }

    get fieldDateStyleOptions() {
        return this.context.fieldDateStyles || [];
    }

    get fieldToggleTypeOptions() {
        return this.context.fieldToggleTypes || [];
    }

    get accessLevelModeOptions() {
        return this.context.accessLevelModes || [];
    }

    get objectCreateTypeOptions() {
        return this.context.objectCreateTypes || [];
    }

    get personAccountsEnabled() {
        return this.context.personAccountsEnabled === true;
    }

    get isPersonAccountModel() {
        return this.settings.objectCreateType === MODEL_PERSON_ACCOUNT;
    }

    get isContactModel() {
        return this.settings.objectCreateType === MODEL_CONTACT;
    }

    get personAccountModelButtonVariant() {
        return this.isPersonAccountModel ? 'brand' : 'neutral';
    }

    get contactModelButtonVariant() {
        return this.isContactModel ? 'brand' : 'neutral';
    }

    get showPersonAccountModelButton() {
        return this.personAccountsEnabled;
    }

    get showPersonAccountsDisabledWarning() {
        return this.isSelfRegistration && this.registrationModelAutoSwitchedToContact;
    }

    get registrationMatchingHelp() {
        if (this.personAccountsEnabled) {
            return 'These settings control how the Self Registration component finds or creates a record. Person Account is the default. You can also create a Contact under a Parent Account. Person Account fields are shown only in Person Account mode.';
        }
        return 'These settings control how the Self Registration component finds or creates a Contact. Choose a Parent Account if Contacts will be created.';
    }

    get     () {
        if (this.isPersonAccountModel) {
            return 'Looks up an existing Person Account and can create one when no match is found. Person* field mappings are shown below. Email and MobilePhone on the form are still mapped to PersonEmail and PersonMobilePhone when a record is created.';
        }
        if (this.isContactModel) {
            return 'Looks up an existing Contact and can create one under the Parent Account you select. Person* field mappings are hidden.';
        }
        return 'Choose Person Account or Business Account / Contact. This sets Object Create Type and a matching Custom Query if the query is still a packaged default.';
    }

    get customQueryHelp() {
        if (this.isPersonAccountModel) {
            return 'SOQL used to find a single Person Account. Form field API names can be used as bind variables, for example :Email.';
        }
        if (this.isContactModel) {
            return 'SOQL used to find a single Contact. Include AccountId. Form field API names can be used as bind variables, for example :Email.';
        }
        return 'SOQL used to find a single Contact, Account or Case. Form field API names can be used as bind variables, for example :Email.';
    }

    get showQueryReviewHint() {
        const query = this._normaliseQuery(this.settings.customQuery);
        if (!query) {
            return false;
        }
        if (this.isPersonAccountModel) {
            return this._isDefaultContactQuery(query);
        }
        if (this.isContactModel) {
            return this._isDefaultPersonAccountQuery(query);
        }
        return false;
    }

    get selectedAccountId() {
        return this.settings.accountId || undefined;
    }

    get businessAccountFilter() {
        return {
            criteria: [
                {
                    fieldPath: 'IsPersonAccount',
                    operator: 'eq',
                    value: false
                }
            ]
        };
    }

    get portalApiNameOptions() {
        return this.context.portalApiNames || [];
    }

    get siteOptions() {
        return (this.context.sites || [])
            .map((site) => ({
                label: site.label,
                value: site.networkId || site.value
            }))
            .filter((site) => site.value);
    }

    get hasSiteOptions() {
        return this.siteOptions.length > 0;
    }

    get hasModeProfileOptions() {
        return this.modeProfileOptions.length > 0;
    }

    get personAccountRecordTypeOptions() {
        return this.context.personAccountRecordTypes || [];
    }

    get hasRecordTypeOptions() {
        return this.personAccountRecordTypeOptions.length > 0;
    }

    get showModeSiteAndProfile() {
        return this.selectedMode !== MODE_PASSWORD;
    }

    get showModeMessages() {
        return this.selectedMode !== MODE_PASSWORD;
    }

    get profileComboboxDisabled() {
        return !this.draftSiteNetworkId || this.isLoadingProfiles;
    }

    get smsLicensed() {
        return this.context.smsLicensed === true;
    }

    get showSmsLicenceWarning() {
        return this.isReady && this.context.smsLicensed === false;
    }

    get showSmsModeButton() {
        return this.smsLicensed;
    }

    get showCreateNotFound() {
        return this.settings.createNotFound === true || this.settings.createNotFound === 'true';
    }

    get showContactAccountLookup() {
        return this.isSelfRegistration && this.isContactModel;
    }

    get showPersonAccountRecordType() {
        return this.isSelfRegistration && this.isPersonAccountModel;
    }

    get showFieldLabel() {
        return this.draftMapping.fieldLabelVariant !== 'label-hidden';
    }

    get showDateStyle() {
        return this.draftMapping.fieldType === 'date' || this.draftMapping.fieldType === 'datetime';
    }

    get showPicklistOptions() {
        return this.draftMapping.fieldType === 'picklist';
    }

    get showLengthFields() {
        const type = this.draftMapping.fieldType;
        return type === 'text' || type === 'email' || type === 'password' || type === 'tel' || type === 'url';
    }

    get showRangeFields() {
        const type = this.draftMapping.fieldType;
        return type === 'number' || type === 'date' || type === 'datetime' || type === 'time';
    }

    get passwordButtonVariant() {
        return this.selectedMode === MODE_PASSWORD ? 'brand' : 'neutral';
    }

    get passwordlessEmailButtonVariant() {
        return this.selectedMode === MODE_PASSWORDLESS_EMAIL ? 'brand' : 'neutral';
    }

    get passwordlessSmsButtonVariant() {
        return this.selectedMode === MODE_PASSWORDLESS_SMS ? 'brand' : 'neutral';
    }

    get modeSummary() {
        switch (this.selectedMode) {
            case MODE_PASSWORDLESS_EMAIL:
                return 'Enables identifier and verification code, keeps Email, and turns off password fields on both Login and Self Registration.';
            case MODE_PASSWORDLESS_SMS:
                return 'Enables MobilePhone, country code, identifier and verification code, and turns off password and Email fields on both Login and Self Registration.';
            default:
                return 'Enables password fields (and Email), and turns off identifier, verification code and SMS fields on both Login and Self Registration.';
        }
    }

    get selectedModeLabel() {
        switch (this.selectedMode) {
            case MODE_PASSWORDLESS_EMAIL:
                return 'Passwordless (Email)';
            case MODE_PASSWORDLESS_SMS:
                return 'Passwordless (SMS)';
            default:
                return 'Password';
        }
    }

    handleTabClick(event) {
        event.preventDefault();
        const nextComponent = event.currentTarget.dataset.component;
        if (nextComponent !== LOGIN && nextComponent !== SELF_REG) {
            return;
        }
        if (nextComponent === this.selectedComponent) {
            return;
        }
        this.selectedComponent = nextComponent;
        this._applyState(nextComponent);
    }

    async _loadForSelectedComponent() {
        this.isBusy = true;
        this.errorMessage = null;
        try {
            await this.loadConfiguration(this.selectedComponent);
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to load configuration.');
        } finally {
            this.isBusy = false;
        }
    }

    handleSettingsSectionToggle(event) {
        this.activeSettingsSection = event.detail.openSections;
    }

    handleSettingsChange(event) {
        const field = event.target.dataset.field;
        if (!field) {
            return;
        }
        const value = this._inputValue(event.target);
        this.settings = {...this.settings, [field]: value};
    }

    handleSettingsCombobox(event) {
        const field = event.target.dataset.field;
        if (!field) {
            return;
        }
        this.settings = {...this.settings, [field]: event.detail.value};
    }

    handleRegistrationModelSelect(event) {
        const model = event.currentTarget.dataset.model;
        if (model !== MODEL_PERSON_ACCOUNT && model !== MODEL_CONTACT) {
            return;
        }
        if (model === MODEL_PERSON_ACCOUNT && !this.personAccountsEnabled) {
            return;
        }

        const currentQuery = this.settings.customQuery;
        const normalisedQuery = this._normaliseQuery(currentQuery);
        const queryIsBlank = !normalisedQuery;
        const queryIsPackagedDefault = this._isDefaultPersonAccountQuery(normalisedQuery) || this._isDefaultContactQuery(normalisedQuery);
        let nextQuery = currentQuery;
        if (queryIsBlank || queryIsPackagedDefault) {
            nextQuery = model === MODEL_PERSON_ACCOUNT ? DEFAULT_PERSON_ACCOUNT_QUERY : DEFAULT_CONTACT_QUERY;
        }

        const nextSettings = {
            ...this.settings,
            objectCreateType: model,
            customQuery: nextQuery
        };
        if (model === MODEL_PERSON_ACCOUNT) {
            nextSettings.accountId = '';
        }
        this.settings = nextSettings;
    }

    handleAccountPickerChange(event) {
        this.settings = {
            ...this.settings,
            accountId: event.detail.recordId || ''
        };
    }

    handleModeSelect(event) {
        const mode = event.currentTarget.dataset.mode;
        if (mode === MODE_PASSWORDLESS_SMS && !this.smsLicensed) {
            return;
        }
        this.selectedMode = mode;
    }

    openModeModal() {
        if (this.selectedMode === MODE_PASSWORDLESS_SMS && !this.smsLicensed) {
            this._toast('error', 'SMS licence required', 'Identity Verification Credits are required before you can switch to Passwordless SMS.');
            return;
        }
        this.draftSiteNetworkId = '';
        this.draftProfileId = this.selfRegState.settings.passwordlessProfileId || '';
        this.modeProfileOptions = this._currentProfileOption();
        this.draftFailedCodeMessage = this.selfRegState.settings.failedCodeVerificationMessage
            || this.loginState.settings.failedCodeVerificationMessage
            || '';
        this.draftSendCodeError = this.selfRegState.settings.portalErrorSendVerificationCode
            || this.loginState.settings.portalErrorSendVerificationCode
            || '';
        this.showModeModal = true;
    }

    closeModeModal() {
        this.showModeModal = false;
        this.isLoadingProfiles = false;
    }

    handleModeSiteChange(event) {
        this.draftSiteNetworkId = event.detail.value;
        this.draftProfileId = '';
        this._loadProfilesForSite(this.draftSiteNetworkId);
    }

    handleModeProfileChange(event) {
        this.draftProfileId = event.detail.value;
    }

    handleModeMessageChange(event) {
        const field = event.target.dataset.field;
        if (field === 'failedCodeVerificationMessage') {
            this.draftFailedCodeMessage = event.target.value;
        } else if (field === 'portalErrorSendVerificationCode') {
            this.draftSendCodeError = event.target.value;
        }
    }

    async _loadProfilesForSite(networkId) {
        if (!networkId) {
            this.modeProfileOptions = this._currentProfileOption();
            return;
        }
        this.isLoadingProfiles = true;
        try {
            const options = await getMemberProfilesForSite({networkId});
            const list = [...(options || [])];
            const current = this.selfRegState.settings.passwordlessProfileId;
            if (current && !list.some((option) => option.value === current)) {
                list.unshift({label: current + ' (current value)', value: current});
            }
            this.modeProfileOptions = list;
            if (current && list.some((option) => option.value === current)) {
                this.draftProfileId = current;
            }
        } catch (error) {
            this.modeProfileOptions = this._currentProfileOption();
            this._toast('error', 'Unable to load profiles', this._errorMessage(error, 'Select another site and try again.'));
        } finally {
            this.isLoadingProfiles = false;
        }
    }

    _currentProfileOption() {
        const current = this.selfRegState.settings.passwordlessProfileId;
        return current ? [{label: current + ' (current value)', value: current}] : [];
    }

    async confirmModeSwitch() {
        if (this.showModeSiteAndProfile && !this.draftProfileId) {
            this._toast('error', 'Passwordless Profile required', 'Select a site, then choose a member profile before applying Passwordless.');
            return;
        }
        this.showModeModal = false;
        this.isBusy = true;
        this.errorMessage = null;
        try {
            const result = await switchAuthenticationMode({
                componentType: this.selectedComponent,
                mode: this.selectedMode,
                optionsJson: JSON.stringify({
                    applyToBoth: true,
                    passwordlessProfileId: this.draftProfileId,
                    failedCodeVerificationMessage: this.draftFailedCodeMessage,
                    portalErrorSendVerificationCode: this.draftSendCodeError
                })
            });
            this._toast('success', 'Authentication mode queued', result.message);
            this._showWarnings(result.warnings);
            this._awaitDeployment(result);
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to switch authentication mode.');
            this.isBusy = false;
        }
    }

    async handleSaveSettings() {
        this.isBusy = true;
        this.errorMessage = null;
        try {
            const result = await saveComponentSettings({
                componentType: this.selectedComponent,
                settingsJson: JSON.stringify(this.settings)
            });
            this._toast('success', 'Component settings queued', result.message);
            this._awaitDeployment(result);
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to save component settings.');
            this.isBusy = false;
        }
    }

    handleNewMapping() {
        const nextOrder = this.mappings.reduce((max, mapping) => {
            const order = Number(mapping.displayOrder) || 0;
            return order > max ? order : max;
        }, 0) + 1;

        this.isNewMapping = true;
        this.draftMapping = {
            ...EMPTY_MAPPING,
            displayOrder: nextOrder,
            portalApiName: 'ALL'
        };
        this.showMappingModal = true;
    }

    handleRowAction(event) {
        const actionName = event.detail.action.name;
        const row = event.detail.row;
        if (actionName === 'edit' && !row.readOnly) {
            this.isNewMapping = false;
            this.draftMapping = {...EMPTY_MAPPING, ...row};
            this.showMappingModal = true;
        }
    }

    closeMappingModal() {
        this.showMappingModal = false;
    }

    handleMappingChange(event) {
        const field = event.target.dataset.field;
        if (!field) {
            return;
        }
        const value = this._inputValue(event.target);
        this.draftMapping = {...this.draftMapping, [field]: value};

        if ((field === 'fieldLabel' || field === 'masterLabel' || field === 'fieldName') && this.isNewMapping && !this.draftMapping.developerNameManual) {
            this.draftMapping = {
                ...this.draftMapping,
                masterLabel: this.draftMapping.masterLabel || this.draftMapping.fieldLabel,
                developerName: this._toDeveloperName(this.draftMapping.masterLabel || this.draftMapping.fieldName || this.draftMapping.fieldLabel)
            };
        }
    }

    handleMappingCombobox(event) {
        const field = event.target.dataset.field;
        if (!field) {
            return;
        }
        const nextMapping = {...this.draftMapping, [field]: event.detail.value};
        if (field === 'fieldLabelVariant' && event.detail.value === 'label-hidden') {
            nextMapping.fieldLabel = '';
        }
        this.draftMapping = nextMapping;
    }

    handleDeveloperNameChange(event) {
        this.draftMapping = {
            ...this.draftMapping,
            developerName: event.target.value,
            developerNameManual: true
        };
    }

    async handleSaveMapping() {
        const inputs = this.template.querySelectorAll('.mapping-modal lightning-input, .mapping-modal lightning-textarea, .mapping-modal lightning-combobox');
        const valid = [...inputs].reduce((isValid, input) => {
            if (typeof input.reportValidity === 'function') {
                input.reportValidity();
                return isValid && input.checkValidity();
            }
            return isValid;
        }, true);

        if (!valid) {
            return;
        }

        const mappingToSave = {...this.draftMapping};
        if (mappingToSave.fieldLabelVariant === 'label-hidden') {
            mappingToSave.fieldLabel = '';
        }

        this.isBusy = true;
        this.errorMessage = null;
        try {
            const result = await saveMapping({
                componentType: this.selectedComponent,
                mappingJson: JSON.stringify(mappingToSave)
            });
            this.showMappingModal = false;
            this._toast('success', this.isNewMapping ? 'New mapping queued' : 'Mapping update queued', result.message);
            this._awaitDeployment(result);
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to save the field mapping.');
            this.isBusy = false;
        }
    }

    async _subscribeToDeployEvents() {
        if (this.deploySubscription) {
            return;
        }
        const channel = this.context.deployEventChannel || DEFAULT_DEPLOY_CHANNEL;
        try {
            this.deploySubscription = await subscribe(channel, -1, (message) => this._handleDeployEvent(message));
            onError((error) => {
                // eslint-disable-next-line no-console
                console.error('Self Registration & Login configuration streaming error', JSON.stringify(error));
            });
        } catch (error) {
            this.deploySubscription = null;
            // eslint-disable-next-line no-console
            console.error('Unable to subscribe to Custom Metadata deployment results', JSON.stringify(error));
        }
    }

    _unsubscribeFromDeployEvents() {
        if (!this.deploySubscription) {
            return;
        }
        unsubscribe(this.deploySubscription);
        this.deploySubscription = null;
    }

    /**
     * Metadata deployments are asynchronous, so the spinner stays up until CmdtMetadataDeployCallback
     * publishes the result for this job. Events for any other job are ignored.
     */
    _awaitDeployment(result) {
        if (!result || !result.jobId) {
            this._reloadConfiguration();
            return;
        }
        this.pendingJobId = result.jobId;
        this._startDeployTimeout();
    }

    _handleDeployEvent(message) {
        const payload = message && message.data ? message.data.payload : null;
        if (!payload || !this._isPendingJob(payload.Job_Id__c)) {
            return;
        }

        this._clearDeployTimeout();
        this.pendingJobId = null;

        if (payload.Status__c === DEPLOY_STATUS_SUCCEEDED) {
            this._reloadConfiguration();
            return;
        }

        this.errorMessage = payload.Error_Message__c
            || 'The Custom Metadata deployment did not succeed. Status: ' + payload.Status__c + '.';
        this.isBusy = false;
    }

    _isPendingJob(jobId) {
        if (!this.pendingJobId || !jobId) {
            return false;
        }
        // Deployment Ids can be returned in either the 15 or 18 character form.
        return String(jobId).substring(0, 15) === String(this.pendingJobId).substring(0, 15);
    }

    async _reloadConfiguration() {
        try {
            await Promise.all([
                this.loadConfiguration(SELF_REG),
                this.loadConfiguration(LOGIN)
            ]);
            this._syncSelectedModeFromSaved();
            this._toast('success', 'Configuration updated', 'The deployment finished and the latest values are shown.');
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'The deployment finished but the latest values could not be reloaded. Use Refresh to try again.');
        } finally {
            this.isBusy = false;
        }
    }

    _startDeployTimeout() {
        this._clearDeployTimeout();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.deployTimeoutId = setTimeout(() => {
            this.deployTimeoutId = null;
            if (!this.pendingJobId) {
                return;
            }
            this.pendingJobId = null;
            this.isBusy = false;
            this.errorMessage = 'The change was queued but no deployment result was received. Use Refresh to check the latest values.';
        }, DEPLOY_TIMEOUT_MS);
    }

    _clearDeployTimeout() {
        if (this.deployTimeoutId) {
            clearTimeout(this.deployTimeoutId);
            this.deployTimeoutId = null;
        }
    }

    _showWarnings(warnings) {
        if (!warnings || warnings.length === 0) {
            return;
        }
        this._toast('warning', 'Some expected mappings were not found', warnings.join(' '));
    }

    _inputValue(target) {
        return target.type === 'checkbox' || target.type === 'toggle' ? target.checked : target.value;
    }

    _toDeveloperName(value) {
        if (!value) {
            return '';
        }
        let cleaned = value.trim().replace(/[^a-zA-Z0-9]+/g, '_').replace(/_+/g, '_').replace(/^_+|_+$/g, '');
        if (!cleaned) {
            return '';
        }
        if (!/^[A-Za-z]/.test(cleaned)) {
            cleaned = 'X' + cleaned;
        }
        return cleaned.substring(0, 40);
    }

    _isMappingForCurrentMode(mapping) {
        if (mapping.personAccountField && !(this.isSelfRegistration && this.isPersonAccountModel)) {
            return false;
        }

        const category = mapping.modeCategory;
        switch (this.authenticationMode) {
            case MODE_PASSWORDLESS_EMAIL:
                return category === 'Passwordless (hidden)' || category === 'Password / Passwordless Email' || category === 'Always available';
            case MODE_PASSWORDLESS_SMS:
                return category === 'Passwordless (hidden)' || category === 'Passwordless SMS' || category === 'Always available';
            default:
                return category === 'Password' || category === 'Password / Passwordless Email' || category === 'Always available';
        }
    }

    _normaliseQuery(query) {
        return (query || '').replace(/\s+/g, ' ').trim().toLowerCase();
    }

    _isDefaultPersonAccountQuery(normalisedQuery) {
        return normalisedQuery === this._normaliseQuery(DEFAULT_PERSON_ACCOUNT_QUERY);
    }

    _isDefaultContactQuery(normalisedQuery) {
        return normalisedQuery === this._normaliseQuery(DEFAULT_CONTACT_QUERY)
            || normalisedQuery === this._normaliseQuery(PACKAGED_CONTACT_QUERY);
    }

    getMappingRowActions(row, doneCallback) {
        if (row.readOnly) {
            doneCallback([]);
            return;
        }
        doneCallback(MAPPING_ACTIONS);
    }

    _errorMessage(error, fallback) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        if (error && error.message) {
            return error.message;
        }
        return fallback;
    }

    _toast(variant, title, message) {
        this.dispatchEvent(new ShowToastEvent({
            title,
            message,
            variant,
            mode: variant === 'warning' ? 'sticky' : 'dismissable'
        }));
    }
}