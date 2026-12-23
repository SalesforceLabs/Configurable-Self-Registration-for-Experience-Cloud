/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Internal Lightning App Page LWC for configuring Custom Metadata used by the
 *                  Login and Self Registration Experience Cloud components.
 *****************************************************************************************************/

import {LightningElement, track} from 'lwc';
import {ShowToastEvent} from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import {subscribe, unsubscribe, onError} from 'lightning/empApi';
import getAdminContext from '@salesforce/apex/CmdtConfigurationController.getAdminContext';
import getConfiguration from '@salesforce/apex/CmdtConfigurationController.getConfiguration';
import saveAllSettings from '@salesforce/apex/CmdtConfigurationController.saveAllSettings';
import saveMapping from '@salesforce/apex/CmdtConfigurationController.saveMapping';
import getMemberProfilesForSite from '@salesforce/apex/CmdtConfigurationController.getMemberProfilesForSite';

const LOGIN = 'Login';
const SELF_REG = 'Self Registration';
const MODE_PASSWORD = 'password';
const MODE_PASSWORDLESS_EMAIL = 'passwordless-email';
const MODE_PASSWORDLESS_SMS = 'passwordless-sms';
const MODEL_PERSON_ACCOUNT = 'Person Account';
const MODEL_CONTACT = 'Contact';
const ALL_PORTALS = 'ALL';
const DEFAULT_PERSON_ACCOUNT_QUERY = 'SELECT Id,PersonEmail FROM Account WHERE PersonEmail = :Email LIMIT 1';
const DEFAULT_CONTACT_QUERY = 'SELECT Id,Email,AccountId FROM Contact WHERE Email = :Email LIMIT 1';
const PACKAGED_CONTACT_QUERY = 'SELECT Id,AccountId FROM Contact WHERE Email = :Email LIMIT 1';
const DEFAULT_DEPLOY_CHANNEL = '/event/Experience_Cloud_CMDT_Deploy__e';
const DEPLOY_TIMEOUT_MS = 60000;
const DEPLOY_STATUS_SUCCEEDED = 'Succeeded';

const MAPPING_ACTIONS = [
    {label: 'Edit', name: 'edit'}
];
const OVERRIDE_ACTIONS = [
    {label: 'Override for this site', name: 'override'}
];
const READ_ONLY_ACTIONS = [
    {label: 'System mapping', name: 'readonly', disabled: true}
];

const PAIRED_REQUIRED_FIELDS = {
    fieldRequired: 'fieldRequiredMessage',
    fieldValidationRegex: 'fieldMessage',
    validateEmailDomain: 'emailDomainValidationMessage',
    fieldMinLength: 'fieldMessageTooShort',
    fieldMaxLength: 'fieldMessageTooLong',
    minimumValue: 'fieldUnderMinimumRangeMessage',
    maximumValue: 'fieldOverMaximumRangeMessage',
    fieldShowIcon: 'fieldIconName'
};

const SLDS2_UTILITY_ICONS = [
    'utility:add',
    'utility:alert',
    'utility:announcement',
    'utility:answer',
    'utility:apps',
    'utility:attach',
    'utility:ban',
    'utility:bookmark',
    'utility:building',
    'utility:call',
    'utility:cases',
    'utility:chat',
    'utility:check',
    'utility:chevrondown',
    'utility:chevronleft',
    'utility:chevronright',
    'utility:chevronup',
    'utility:clear',
    'utility:clock',
    'utility:close',
    'utility:company',
    'utility:copy',
    'utility:date_input',
    'utility:date_time',
    'utility:delete',
    'utility:desktop',
    'utility:download',
    'utility:edit',
    'utility:email',
    'utility:error',
    'utility:event',
    'utility:favorite',
    'utility:file',
    'utility:filter',
    'utility:filterList',
    'utility:groups',
    'utility:help',
    'utility:hide',
    'utility:home',
    'utility:identity',
    'utility:image',
    'utility:info',
    'utility:info_alt',
    'utility:key',
    'utility:knowledge_base',
    'utility:link',
    'utility:list',
    'utility:location',
    'utility:lock',
    'utility:logout',
    'utility:magicwand',
    'utility:mobile_devices',
    'utility:moneybag',
    'utility:new',
    'utility:note',
    'utility:notification',
    'utility:number_input',
    'utility:open',
    'utility:page',
    'utility:password',
    'utility:people',
    'utility:phone_portrait',
    'utility:photo',
    'utility:pin',
    'utility:preview',
    'utility:priority',
    'utility:privacy',
    'utility:question',
    'utility:record',
    'utility:refresh',
    'utility:reply',
    'utility:reset_password',
    'utility:ribbon',
    'utility:save',
    'utility:search',
    'utility:send',
    'utility:settings',
    'utility:share',
    'utility:shield',
    'utility:sms',
    'utility:success',
    'utility:sync',
    'utility:text',
    'utility:touch_action',
    'utility:unlock',
    'utility:upload',
    'utility:user',
    'utility:user_role',
    'utility:verified',
    'utility:warning',
    'utility:world',
    'utility:zoomin',
    'utility:zoomout'
].map((icon) => ({label: icon, value: icon}));

const NONE_OPTION = {label: '-- None --', value: ''};
const ICON_POSITION_LEFT = 'left';
const ICON_POSITION_RIGHT = 'right';
const ICON_POSITION_CUSTOM = 'custom';
const ICON_POSITION_OPTIONS = [
    NONE_OPTION,
    {label: 'Left', value: ICON_POSITION_LEFT},
    {label: 'Right', value: ICON_POSITION_RIGHT},
    {label: 'Custom', value: ICON_POSITION_CUSTOM}
];
const LABEL_VARIANT_HIDDEN = 'label-hidden';
// Icon class suffix for each Field Label Variant, matching the input-icon-label-* classes in the Self Registration and Login components.
const ICON_CLASS_SEGMENTS = {
    standard: 'shown',
    'label-inline': 'inline',
    'label-hidden': 'hidden'
};

/**
 * Returns the Parent Class and Icon Class for a Left or Right icon position, or null when the position is Custom.
 */
function buildIconClasses(labelVariant, iconPosition) {
    if (iconPosition !== ICON_POSITION_LEFT && iconPosition !== ICON_POSITION_RIGHT) {
        return null;
    }
    const segment = ICON_CLASS_SEGMENTS[labelVariant] || ICON_CLASS_SEGMENTS.standard;
    return {
        fieldParentClass: 'slds-input-has-icon_' + iconPosition,
        fieldIconClass: 'input-icon-label-' + segment + '-' + iconPosition
    };
}

function sortedClassTokens(value) {
    return String(value || '').trim().split(/\s+/).filter(Boolean).sort().join(' ');
}

function syncFieldClassTop(fieldClass, shouldHaveTop) {
    const raw = String(fieldClass || '');
    const tokens = raw.trim().split(/\s+/).filter(Boolean);
    const hasTop = tokens.includes('top');
    if (shouldHaveTop === hasTop) {
        return raw;
    }
    return shouldHaveTop
        ? [...tokens, 'top'].join(' ')
        : tokens.filter((token) => token !== 'top').join(' ');
}

/**
 * Works out the icon position from the saved classes so existing mappings open with the matching Left or Right
 * choice. Anything that does not exactly match a preset is treated as Custom so hand-written classes are kept.
 */
function inferIconSettings(mapping) {
    const parentClass = String(mapping.fieldParentClass || '').trim();
    const iconClass = String(mapping.fieldIconClass || '').trim();
    if (!parentClass && !iconClass) {
        return {iconPosition: ''};
    }
    const match = [ICON_POSITION_LEFT, ICON_POSITION_RIGHT].find((position) => {
        const expected = buildIconClasses(mapping.fieldLabelVariant, position);
        return sortedClassTokens(expected.fieldParentClass) === sortedClassTokens(parentClass)
            && expected.fieldIconClass === iconClass;
    });
    return {iconPosition: match || ICON_POSITION_CUSTOM};
}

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
    // UI-only: drives Parent Class and Icon Class, and is not saved to the mapping.
    iconPosition: '',
    fieldToggleIconName: '',
    fieldToggleType: '',
    fieldRequired: false,
    fieldRequiredMessage: '',
    fieldValidationRegex: '',
    fieldMessage: '',
    validateEmailDomain: false,
    emailDomainValidationMessage: '',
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
    isLoadingProfiles = false;
    selectedPortal = ALL_PORTALS;
    draftProfileId = '';
    draftFailedCodeMessage = '';
    draftSendCodeError = '';
    modesOutOfSync = false;
    @track modeProfileOptions = [];
    activeSections = ['site', 'authentication', 'settings'];
    passwordlessSections = ['passwordlessProfile'];
    activeSettingsSection = ['buttons', 'matching', 'mappings'];
    savedSnapshot;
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
            if (!this.portalOptions.some((option) => option.value === this.selectedPortal)) {
                this.selectedPortal = ALL_PORTALS;
            }
            await this._loadPortalConfiguration();
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to load the configuration utility.');
        } finally {
            this.isBusy = false;
            this.isReady = true;
        }
    }

    async _loadPortalConfiguration() {
        const [selfReg, login] = await Promise.all([
            getConfiguration({componentType: SELF_REG, portalName: this.selectedPortal}),
            getConfiguration({componentType: LOGIN, portalName: this.selectedPortal})
        ]);
        this._storeState(SELF_REG, selfReg);
        this._storeState(LOGIN, login);
        this._applyState(this.selectedComponent);
        this._syncSelectedModeFromSaved();
        this._resetAuthenticationDrafts();
        this._captureSnapshot();
        this._loadProfilesForSite(this.selectedPortalNetworkId);
    }

    async loadConfiguration(componentType) {
        const typeToLoad = componentType || this.selectedComponent;
        const configuration = await getConfiguration({componentType: typeToLoad, portalName: this.selectedPortal});
        this._storeState(typeToLoad, configuration);
        if (typeToLoad === this.selectedComponent) {
            this._applyState(typeToLoad);
        }
    }

    _storeState(componentType, configuration) {
        const settings = configuration.settings ? {...configuration.settings} : {};
        const state = {
            settings: componentType === SELF_REG ? this._alignRegistrationModelWithOrg(settings) : settings,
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
        this.needsInputSync = true;
    }

    // Edits to the component that is not on screen would be lost when the tabs are swapped, so the
    // in-progress values are pushed back onto the stored state before the other component is shown.
    _stashActiveComponent() {
        const state = this.isLogin ? this.loginState : this.selfRegState;
        const stashed = {...state, settings: {...this.settings}};
        if (this.isLogin) {
            this.loginState = stashed;
        } else {
            this.selfRegState = stashed;
        }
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

    _alignRegistrationModelWithOrg(settings) {
        return this.personAccountsEnabled
            ? this._ensureDefaultPersonAccountModel(settings)
            : this._ensureContactRegistrationModel(settings);
    }

    _ensureContactRegistrationModel(settings) {
        if (settings.objectCreateType === MODEL_CONTACT) {
            this.registrationModelAutoSwitchedToContact = false;
            return settings;
        }

        const wasPersonAccount = settings.objectCreateType === MODEL_PERSON_ACCOUNT;
        const normalisedQuery = this._normaliseQuery(settings.customQuery);
        const nextQuery = !normalisedQuery || this._isDefaultPersonAccountQuery(normalisedQuery)
            ? DEFAULT_CONTACT_QUERY
            : settings.customQuery;

        this.registrationModelAutoSwitchedToContact = wasPersonAccount;
        return {
            ...settings,
            objectCreateType: MODEL_CONTACT,
            customQuery: nextQuery
        };
    }

    _ensureDefaultPersonAccountModel(settings) {
        this.registrationModelAutoSwitchedToContact = false;
        if (settings.objectCreateType === MODEL_PERSON_ACCOUNT || settings.objectCreateType === MODEL_CONTACT) {
            return settings;
        }

        const normalisedQuery = this._normaliseQuery(settings.customQuery);
        const nextQuery = !normalisedQuery || this._isDefaultContactQuery(normalisedQuery)
            ? DEFAULT_PERSON_ACCOUNT_QUERY
            : settings.customQuery;

        return {
            ...settings,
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

    _resetAuthenticationDrafts() {
        this.draftProfileId = this.selfRegState.settings.passwordlessProfileId || '';
        this.modeProfileOptions = this._currentProfileOption();
        this.draftFailedCodeMessage = this.selfRegState.settings.failedCodeVerificationMessage
            || this.loginState.settings.failedCodeVerificationMessage
            || '';
        this.draftSendCodeError = this.selfRegState.settings.portalErrorSendVerificationCode
            || this.loginState.settings.portalErrorSendVerificationCode
            || '';
    }

    /**
     * The Save button and the unsaved changes warning compare the values on screen with the values that were
     * shown when the configuration was last loaded, so a freshly loaded page is never reported as changed.
     * Field mappings are excluded because they deploy from the mapping modal.
     */
    _captureSnapshot() {
        this.savedSnapshot = this._stateKey();
    }

    _stateKey() {
        return JSON.stringify({
            login: this._comparableSettings(this.isLogin ? this.settings : this.loginState.settings),
            selfReg: this._comparableSettings(this.isSelfRegistration ? this.settings : this.selfRegState.settings),
            mode: this.selectedMode,
            profileId: this.draftProfileId,
            failedCodeMessage: this.draftFailedCodeMessage,
            sendCodeError: this.draftSendCodeError
        });
    }

    // Key order and blank values vary between what Apex returns and what the inputs write back, so both are
    // normalised before the comparison to avoid reporting changes the user did not make.
    _comparableSettings(settings) {
        const source = settings || {};
        return Object.keys(source)
            .sort()
            .reduce((comparable, key) => {
                const value = source[key];
                comparable[key] = value === null || value === undefined ? '' : value;
                return comparable;
            }, {});
    }

    get isSelfRegistration() {
        return this.selectedComponent === SELF_REG;
    }

    get isLogin() {
        return this.selectedComponent === LOGIN;
    }

    get loggingHelpText() {
        return `Writes ${this.componentTypeLabel} activity to the Experience Cloud Log object.`;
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
        if (this.isSiteOverride) {
            return 'Override field mapping for ' + this.selectedPortal;
        }
        return this.isNewMapping ? 'New field mapping' : 'Edit field mapping';
    }

    get mappingKeyField() {
        return 'rowKey';
    }

    get hasMappings() {
        return this.visibleMappings.length > 0;
    }

    get visibleMappings() {
        const siteFieldNames = new Set((this.mappings || [])
            .filter((mapping) => !this.isAllPortals && mapping.portalApiName === this.selectedPortal)
            .map((mapping) => (mapping.fieldName || '').toLowerCase()));
        const portalMappings = (this.mappings || []).filter((mapping) => this._isMappingForCurrentMode(mapping)
            && this._isMappingForSelectedPortal(mapping, siteFieldNames));
        if (!(this.isSelfRegistration && this.isPersonAccountModel)) {
            return portalMappings;
        }
        // A Person Account site uses the Person* mapping in place of its standard pair, e.g. PersonEmail instead of Email.
        const personFieldNames = new Set(portalMappings
            .filter((mapping) => mapping.personAccountField)
            .map((mapping) => (mapping.fieldName || '').toLowerCase()));
        return portalMappings.filter((mapping) => mapping.personAccountField
            || !personFieldNames.has(('Person' + (mapping.fieldName || '')).toLowerCase()));
    }

    // A site mapping replaces the ALL mapping for the same field, so the replaced ALL mapping is not shown for that site.
    _isMappingForSelectedPortal(mapping, siteFieldNames) {
        if (this.isAllPortals) {
            return mapping.portalApiName === ALL_PORTALS;
        }
        if (mapping.portalApiName === this.selectedPortal) {
            return true;
        }
        return mapping.portalApiName === ALL_PORTALS && !siteFieldNames.has((mapping.fieldName || '').toLowerCase());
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

    _withBlankOption(options) {
        return [NONE_OPTION, ...(options || [])];
    }

    get fieldTypeOptions() {
        return this._withBlankOption(this.context.fieldTypes);
    }

    get fieldLabelVariantOptions() {
        return this._withBlankOption(this.context.fieldLabelVariants);
    }

    get fieldDateStyleOptions() {
        return this._withBlankOption(this.context.fieldDateStyles);
    }

    get fieldToggleTypeOptions() {
        return this._withBlankOption(this.context.fieldToggleTypes);
    }

    get accessLevelModeOptions() {
        return this._withBlankOption(this.context.accessLevelModes);
    }

    get objectCreateTypeOptions() {
        return this._withBlankOption(this.context.objectCreateTypes);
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

    get componentTypeLabel() {
        return this.isSelfRegistration ? 'Self Registration' : 'Login';
    }

    get registrationModelSummary() {
        if (this.isPersonAccountModel) {
            return 'Looks up an existing Person Account and can create one when no match is found. Person* field mappings are shown below and replace their standard pair (PersonEmail replaces Email). The standard mapping is hidden and deactivated when you save. Without a Person* pair, Email and MobilePhone are still mapped to PersonEmail and PersonMobilePhone when a record is created.';
        }
        if (this.isContactModel) {
            return 'Looks up an existing Contact and can create one under the Parent Account you select. Person* field mappings are hidden and deactivated when you save, and their standard pair (Email for PersonEmail) is activated.';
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

    get portalOptions() {
        const sites = (this.context.sites || [])
            .filter((site) => site.value)
            .map((site) => ({label: site.label + ' (' + site.value + ')', value: site.value}));
        return [{label: 'All sites (default)', value: ALL_PORTALS}, ...sites];
    }

    get isAllPortals() {
        return this.selectedPortal === ALL_PORTALS;
    }

    get selectedPortalNetworkId() {
        if (this.isAllPortals) {
            return ALL_PORTALS;
        }
        const site = (this.context.sites || []).find((option) => option.value === this.selectedPortal);
        return site && site.networkId ? site.networkId : '';
    }

    get selectedSiteName() {
        const site = (this.context.sites || []).find((option) => option.value === this.selectedPortal);
        return site && site.label ? site.label : this.selectedPortal;
    }

    get authenticationModeDescription() {
        const scope = this.isAllPortals ? 'all sites' : this.selectedSiteName;
        return `Choose the authentication mode for ${scope}.`;
    }

    // A site without its own records is shown the ALL values; saving creates the site's records.
    get portalUsesDefaults() {
        return !this.isAllPortals
            && (this.loginState.settings.exists === false || this.selfRegState.settings.exists === false);
    }

    get profileHelpText() {
        const scope = this.isAllPortals
            ? 'Only Customer or Partner Community profiles that are members of every site are listed.'
            : 'Only Customer or Partner Community profiles that are members of the selected site are listed.';
        return `Used when Self Registration creates the user (Login does not need its own profile). ${scope}`;
    }

    get hasModeProfileOptions() {
        return this.modeProfileOptions.length > 0;
    }

    get showPasswordlessSections() {
        return this.isPasswordlessMode && !this.isLoadingProfiles && this.hasModeProfileOptions;
    }

    get showNoProfilesError() {
        return this.isPasswordlessMode && !this.isLoadingProfiles && !this.hasModeProfileOptions;
    }

    get personAccountRecordTypeOptions() {
        return this._withBlankOption(this.context.personAccountRecordTypes);
    }

    get hasRecordTypeOptions() {
        return (this.context.personAccountRecordTypes || []).length > 0;
    }

    get isPasswordlessMode() {
        return this.selectedMode !== MODE_PASSWORD;
    }

    // Moving Self Registration off Person Account is a change the org needs but the record does not have yet,
    // so it is treated as outstanding even though the user did not type anything.
    get hasUnsavedChanges() {
        if (this.registrationModelAutoSwitchedToContact) {
            return true;
        }
        return this.savedSnapshot !== undefined && this._stateKey() !== this.savedSnapshot;
    }

    get saveDisabled() {
        return this.isBusy
            || (this.isPasswordlessMode && (this.isLoadingProfiles || !this.hasModeProfileOptions))
            || !(this.hasUnsavedChanges || this.portalUsesDefaults);
    }

    get modeOptions() {
        const options = [
            {label: 'Password', value: MODE_PASSWORD},
            {label: 'Passwordless (Email)', value: MODE_PASSWORDLESS_EMAIL}
        ];
        if (this.smsLicensed) {
            options.push({label: 'Passwordless (SMS)', value: MODE_PASSWORDLESS_SMS});
        }
        const passwordlessBlocked = this.isLoadingProfiles || !this.hasModeProfileOptions;
        return options.map((option) => {
            const selected = option.value === this.selectedMode;
            const disabled = option.value !== MODE_PASSWORD && passwordlessBlocked && !selected;
            return {
                ...option,
                selected,
                variant: selected ? 'brand' : 'neutral',
                disabled,
                title: disabled && !this.isLoadingProfiles
                    ? this.passwordlessUnavailableMessage
                    : option.label
            };
        });
    }

    get showPasswordlessUnavailableHint() {
        return !this.isPasswordlessMode && !this.isLoadingProfiles && !this.hasModeProfileOptions;
    }

    get passwordlessUnavailableMessage() {
        if (this.isAllPortals) {
            return 'Passwordless modes are not supported for All sites (default) settings. Select a specific site to configure passwordless authentication.';
        }
        return 'Passwordless modes are unavailable because no Customer or Partner Community member profiles were found for the selected site.';
    }

    get profileComboboxDisabled() {
        return !this.selectedPortalNetworkId || this.isLoadingProfiles;
    }

    get smsLicensed() {
        return this.context.smsLicensed === true;
    }

    get showSmsLicenceWarning() {
        return this.isReady && this.context.smsLicensed === false;
    }

    get showCreateNotFound() {
        return this.settings.createNotFound === true || this.settings.createNotFound === 'true';
    }

    get isBlockedEmailDomainsRequired() {
        return this._isBlockedEmailDomainsRequired(this.settings);
    }

    _isBlockedEmailDomainsRequired(settings) {
        return Boolean(settings && settings.emailDomainValidatorClass && String(settings.emailDomainValidatorClass).trim());
    }

    get showContactAccountLookup() {
        return this.isSelfRegistration && this.isContactModel;
    }

    get showPersonAccountRecordType() {
        return this.isSelfRegistration && this.isPersonAccountModel && this.showCreateNotFound;
    }

    //Validate Email Domain only exists on Custom Registration Configuration, so it is hidden on Login mappings.
    get showValidateEmailDomain() {
        return this.isSelfRegistration;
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

    _hasMappingValue(value) {
        return value !== null && value !== undefined && String(value).trim() !== '';
    }

    get isRequiredMessageRequired() {
        return Boolean(this.draftMapping.fieldRequired);
    }

    get isRegexMessageRequired() {
        return this._hasMappingValue(this.draftMapping.fieldValidationRegex);
    }

    get isEmailDomainValidationMessageRequired() {
        return Boolean(this.draftMapping.validateEmailDomain);
    }

    get isTooShortMessageRequired() {
        return this._hasMappingValue(this.draftMapping.fieldMinLength);
    }

    get isTooLongMessageRequired() {
        return this._hasMappingValue(this.draftMapping.fieldMaxLength);
    }

    get isUnderRangeMessageRequired() {
        return this._hasMappingValue(this.draftMapping.minimumValue);
    }

    get isOverRangeMessageRequired() {
        return this._hasMappingValue(this.draftMapping.maximumValue);
    }

    get isIconNameRequired() {
        return Boolean(this.draftMapping.fieldShowIcon);
    }

    get iconNameOptions() {
        return this._buildUtilityIconOptions(this.draftMapping.fieldIconName);
    }

    get toggleIconNameOptions() {
        return this._buildUtilityIconOptions(this.draftMapping.fieldToggleIconName);
    }

    get iconPositionOptions() {
        return ICON_POSITION_OPTIONS;
    }

    get showCustomIconClasses() {
        return this.draftMapping.iconPosition === ICON_POSITION_CUSTOM;
    }

    _buildUtilityIconOptions(currentValue) {
        const options = [{label: '-- None --', value: ''}, ...SLDS2_UTILITY_ICONS];
        const trimmed = currentValue ? String(currentValue).trim() : '';
        if (trimmed && !options.some((option) => option.value === trimmed)) {
            options.splice(1, 0, {label: trimmed, value: trimmed});
        }
        return options;
    }

    get modeSummary() {
        switch (this.selectedMode) {
            case MODE_PASSWORDLESS_EMAIL:
                return 'Users register and log in with an email address and a one-time verification code.';
            case MODE_PASSWORDLESS_SMS:
                return 'Users register and log in with a mobile phone number and a one-time verification code.';
            default:
                return 'Users register and log in with an email address and password, plus any configured field mappings.';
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
        this._stashActiveComponent();
        this.selectedComponent = nextComponent;
        this._applyState(nextComponent);
    }

    handleSectionToggle(event) {
        this.activeSections = event.detail.openSections;
    }

    handlePasswordlessSectionToggle(event) {
        event.stopPropagation();
        this.passwordlessSections = event.detail.openSections;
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
        const mode = event.currentTarget.dataset.value;
        const option = this.modeOptions.find((candidate) => candidate.value === mode);
        if (!option || option.disabled || mode === this.selectedMode) {
            return;
        }
        this.selectedMode = mode;
        if (mode !== MODE_PASSWORD && !this.passwordlessSections.includes('passwordlessProfile')) {
            this.passwordlessSections = [...this.passwordlessSections, 'passwordlessProfile'];
        }
    }

    async handlePortalChange(event) {
        const nextPortal = event.detail.value;
        if (!nextPortal || nextPortal === this.selectedPortal) {
            return;
        }
        if (this.hasUnsavedChanges) {
            const confirmed = await LightningConfirm.open({
                message: 'You have unsaved changes for the current site. Switching site discards them.',
                label: 'Discard unsaved changes?',
                theme: 'warning'
            });
            if (!confirmed) {
                const combobox = this.template.querySelector('lightning-combobox[data-id="portalName"]');
                if (combobox) {
                    combobox.value = this.selectedPortal;
                }
                return;
            }
        }

        this.selectedPortal = nextPortal;
        this.isBusy = true;
        this.errorMessage = null;
        try {
            await this._loadPortalConfiguration();
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to load the configuration for this site.');
        } finally {
            this.isBusy = false;
        }
    }

    handleModeProfileChange(event) {
        this.draftProfileId = event.detail.value;
    }

    handleModeMessageChange(event) {
        const field = event.target.dataset.modeField;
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
                list.unshift({label: current + ' (saved value, not a member)', value: current});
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

    _validateRequiredSettings() {
        const buttonFields = [
            {field: 'buttonLabel', label: 'Button Label', section: 'buttons'},
            {field: 'portalRedirect', label: 'Portal Redirect', section: 'buttons'},
            {field: 'buttonWaitingMessage', label: 'Button Waiting Message', section: 'buttons'},
            {field: 'buttonAwaitingCodeMessage', label: 'Button Awaiting Code Message', section: 'buttons'}
        ];
        const loginRequired = [
            ...buttonFields,
            {field: 'incorrectUserCredentialsErrorMessage', label: 'Incorrect User Credentials Error', section: 'errors'},
            {field: 'userLockedOutErrorMessage', label: 'User Locked Out Error', section: 'errors'},
            {field: 'blockUserErrorMessage', label: 'Block User Error', section: 'errors'}
        ];
        const selfRegRequired = [
            ...buttonFields,
            {field: 'customQuery', label: 'Custom Query', section: 'matching'},
            {field: 'accessLevelMode', label: 'Access Level Mode', section: 'matching'},
            {field: 'passwordMatchError', label: 'Password Match Error', section: 'errors'},
            {field: 'usernameTakenMessage', label: 'Username Taken Message', section: 'errors'},
            {field: 'noRecordFoundError', label: 'No Record Found Error', section: 'errors'},
            {field: 'multipleRecordsFoundError', label: 'Multiple Records Found Error', section: 'errors'},
            {field: 'errorOnCreate', label: 'Error On Create', section: 'errors'},
            {field: 'portalLoginError', label: 'Portal Login Error', section: 'errors'},
            {field: 'portalRegistrationError', label: 'Portal Registration Error', section: 'errors'},
            {field: 'portalRegistrationUserExists', label: 'User Already Registered Message', section: 'errors'}
        ];

        const missingLogin = loginRequired.filter(
            (item) => !String(this.loginState.settings[item.field] || '').trim()
        );
        const missingSelfReg = selfRegRequired.filter(
            (item) => !String(this.selfRegState.settings[item.field] || '').trim()
        );

        if (!missingLogin.length && !missingSelfReg.length) {
            return true;
        }

        const activeMissing = this.isSelfRegistration ? missingSelfReg : missingLogin;
        if (activeMissing.length) {
            const sectionsToOpen = new Set(Array.isArray(this.activeSettingsSection) ? this.activeSettingsSection : []);
            activeMissing.forEach((item) => sectionsToOpen.add(item.section));
            this.activeSettingsSection = Array.from(sectionsToOpen);

            activeMissing.forEach((item) => {
                const input = this.template.querySelector(`[data-field="${item.field}"]`);
                if (input && typeof input.reportValidity === 'function') {
                    input.reportValidity();
                }
            });
        }

        const messages = [];
        if (missingLogin.length) {
            messages.push('Login: ' + missingLogin.map((item) => item.label).join(', '));
        }
        if (missingSelfReg.length) {
            messages.push('Self Registration: ' + missingSelfReg.map((item) => item.label).join(', '));
        }
        this._toast('error', 'Required fields missing', messages.join('. '));
        return false;
    }

    /**
     * Deploys Login, Self Registration and the authentication mode as a single Custom Metadata job.
     * Field mappings are not included; they deploy from the mapping modal.
     */
    async handleSaveSettings() {
        this._stashActiveComponent();

        if (!this._validateRequiredSettings()) {
            return;
        }

        if (this.isPasswordlessMode && !this.draftProfileId) {
            this._toast('error', 'Passwordless Profile required', 'Choose a member profile for the selected site before saving a passwordless mode.');
            return;
        }

        const selfRegSettings = this.selfRegState.settings;
        if (this._isBlockedEmailDomainsRequired(selfRegSettings) && !String(selfRegSettings.blockedEmailDomains || '').trim()) {
            const textarea = this.template.querySelector('lightning-textarea[data-field="blockedEmailDomains"]');
            if (textarea) {
                textarea.reportValidity();
            }
            this._toast('error', 'Blocked Email Domains required', 'Enter at least one blocked domain in the Self Registration settings, or clear the Email Domain Validator Class.');
            return;
        }

        this.isBusy = true;
        this.errorMessage = null;
        try {
            const result = await saveAllSettings({
                loginSettingsJson: JSON.stringify(this.loginState.settings),
                selfRegSettingsJson: JSON.stringify(this.selfRegState.settings),
                mode: this.selectedMode,
                optionsJson: JSON.stringify({
                    portalName: this.selectedPortal,
                    passwordlessProfileId: this.draftProfileId,
                    failedCodeVerificationMessage: this.draftFailedCodeMessage,
                    portalErrorSendVerificationCode: this.draftSendCodeError
                })
            });
            this._toast('success', 'Configuration queued', result.message);
            this._showWarnings(result.warnings);
            this._awaitDeployment(result);
        } catch (error) {
            this.errorMessage = this._errorMessage(error, 'Unable to save the configuration.');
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
            portalApiName: this.selectedPortal
        };
        this.showMappingModal = true;
    }

    handleRowAction(event) {
        const actionName = event.detail.action.name;
        const row = event.detail.row;
        if (row.readOnly) {
            return;
        }
        if (actionName === 'edit' && !this._isSharedMappingOnSite(row)) {
            this.isNewMapping = false;
            this.draftMapping = this._toDraftMapping(row);
            this.showMappingModal = true;
        }
        if (actionName === 'override' && this._isSharedMappingOnSite(row)) {
            const {id, rowKey, ...shared} = row;
            this.isNewMapping = true;
            this.draftMapping = this._toDraftMapping({
                ...shared,
                portalApiName: this.selectedPortal,
                developerName: this._toDeveloperName((row.fieldName || row.developerName) + '_' + this.selectedPortal),
                developerNameManual: true
            });
            this.showMappingModal = true;
        }
    }

    // An ALL mapping is used by every site, so from a site it can only be overridden, never edited.
    _isSharedMappingOnSite(mapping) {
        return !this.isAllPortals && mapping.portalApiName === ALL_PORTALS;
    }

    get isSiteOverride() {
        return this.isNewMapping && !this.isAllPortals && this.draftMapping.portalApiName === this.selectedPortal
            && (this.mappings || []).some((mapping) => mapping.portalApiName === ALL_PORTALS
                && (mapping.fieldName || '').toLowerCase() === (this.draftMapping.fieldName || '').toLowerCase());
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
        this.draftMapping = this._applyIconPreset({...this.draftMapping, [field]: value});

        if ((field === 'fieldLabel' || field === 'masterLabel' || field === 'fieldName') && this.isNewMapping && !this.draftMapping.developerNameManual) {
            this.draftMapping = {
                ...this.draftMapping,
                masterLabel: this.draftMapping.masterLabel || this.draftMapping.fieldLabel,
                developerName: this._toDeveloperName(this.draftMapping.masterLabel || this.draftMapping.fieldName || this.draftMapping.fieldLabel)
            };
        }

        const pairedField = PAIRED_REQUIRED_FIELDS[field];
        if (pairedField) {
            // Wait for LWC to apply the updated `required` attribute before reporting validity on the UI.
            Promise.resolve().then(() => {
                const pairedInput = this.template.querySelector(`.mapping-modal [data-field="${pairedField}"]`);
                if (pairedInput && typeof pairedInput.reportValidity === 'function') {
                    pairedInput.reportValidity();
                }
            });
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
        if (field === 'iconPosition' && event.detail.value === ICON_POSITION_CUSTOM && this.draftMapping.iconPosition !== ICON_POSITION_CUSTOM) {
            nextMapping.fieldParentClass = '';
            nextMapping.fieldIconClass = '';
        }
        this.draftMapping = this._applyIconPreset(nextMapping);
    }

    _toDraftMapping(source) {
        const mapping = {...EMPTY_MAPPING, ...source};
        return {
            ...mapping,
            fieldParentClass: mapping.fieldParentClass || '',
            fieldIconClass: mapping.fieldIconClass || '',
            fieldToggleType: mapping.fieldToggleType || '',
            ...inferIconSettings(mapping)
        };
    }

    /**
     * Sets Parent Class and Icon Class from Icon Position and Field Label Variant, and keeps the 'top' class in
     * Field Class when using an icon with label-hidden. Custom leaves Parent Class and Icon Class as typed.
     */
    _applyIconPreset(mapping) {
        const shouldHaveTop = Boolean(mapping.fieldShowIcon) && mapping.fieldLabelVariant === LABEL_VARIANT_HIDDEN;
        const fieldClass = syncFieldClassTop(mapping.fieldClass, shouldHaveTop);
        if (mapping.iconPosition === ICON_POSITION_CUSTOM) {
            return {...mapping, fieldClass};
        }
        const classes = mapping.fieldShowIcon
            ? buildIconClasses(mapping.fieldLabelVariant, mapping.iconPosition)
            : {fieldParentClass: '', fieldIconClass: ''};
        return {...mapping, fieldClass, ...(classes || {fieldParentClass: '', fieldIconClass: ''})};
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

        const mappingToSave = this._applyIconPreset({...this.draftMapping});
        delete mappingToSave.iconPosition;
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
            this._resetAuthenticationDrafts();
            this._captureSnapshot();
            this._loadProfilesForSite(this.selectedPortalNetworkId);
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
        this._toast('warning', 'Check before you continue', warnings.join(' '));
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
            doneCallback(READ_ONLY_ACTIONS);
            return;
        }
        doneCallback(this._isSharedMappingOnSite(row) ? OVERRIDE_ACTIONS : MAPPING_ACTIONS);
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