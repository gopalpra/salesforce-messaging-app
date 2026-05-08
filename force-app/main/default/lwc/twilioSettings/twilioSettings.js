import { LightningElement, track } from 'lwc';
import getSettings from '@salesforce/apex/TwilioSettingsController.getSettings';
import saveSettings from '@salesforce/apex/TwilioSettingsController.saveSettings';
import saveSettingsWithObjects from '@salesforce/apex/TwilioSettingsController.saveSettingsWithObjects';
import testConnection from '@salesforce/apex/TwilioSettingsController.testConnection';
import getConfiguredObjects from '@salesforce/apex/TwilioSettingsController.getConfiguredObjects';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class TwilioSettings extends LightningElement {
    @track accountSid = '';
    @track authToken = '';
    @track whatsAppNumber = '';
    @track smsNumber = '';
    @track isLoading = false;
    @track isTesting = false;
    @track showPassword = false;

    @track objectOptions = [];
    @track selectedObjects = [];
    @track isObjectsLoading = false;
    @track isObjectsSaving = false;

    connectedCallback() {
        this.loadSettings();
        this.loadObjects();
    }

    // ─── Settings Load ──────────────────────────────────────
    loadSettings() {
        this.isLoading = true;
        getSettings()
            .then(data => {
                if (data) {
                    this.accountSid     = data.accountSid     || '';
                    this.authToken      = data.authToken      || '';
                    this.smsNumber      = data.smsNumber      || '';

                    let wa = data.whatsAppNumber || '';
                    if (wa.startsWith('whatsapp:')) {
                        wa = wa.replace('whatsapp:', '');
                    }
                    this.whatsAppNumber = wa;

                    //  If records exist, display them — otherwise leave it blank
                    if (data.defaultObjects && data.defaultObjects.trim() !== '') {
                        this.selectedObjects = data.defaultObjects
                            .split(',')
                            .map(o => o.trim())
                            .filter(o => o !== '');
                    } else {
                        this.selectedObjects = [];
                    }
                }
            })
            .catch(error => {
                const msg = error?.body?.message || 'Failed to load settings';
                this.showToast('Error', msg, 'error');
                this.selectedObjects = [];
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    // ─── Objects Load ───────────────────────────────────────
    loadObjects() {
        this.isObjectsLoading = true;
        getConfiguredObjects()
            .then(data => {
                if (data && data.length > 0) {
                    this.objectOptions = data.map(obj => ({
                        label: obj.label,
                        value: obj.value
                    }));
                } else {
                    this.objectOptions = [];
                }
            })
            .catch(error => {
                console.error('Error loading objects:', error);
                this.objectOptions = [];
            })
            .finally(() => {
                this.isObjectsLoading = false;
            });
    }

    // ─── Handlers ───────────────────────────────────────────
    handleAccountSidChange(event)     { this.accountSid     = event.target.value; }
    handleAuthTokenChange(event)      { this.authToken      = event.target.value; }
    handleWhatsAppNumberChange(event) { this.whatsAppNumber = event.target.value; }
    handleSmsNumberChange(event)      { this.smsNumber      = event.target.value; }

    handleObjectChange(event) {
        this.selectedObjects = event.detail.value;
    }

    togglePasswordVisibility() {
        this.showPassword = !this.showPassword;
    }

    // ─── Test Connection ────────────────────────────────────
    handleTest() {
        if (!this.accountSid || !this.authToken) {
            this.showToast('Warning', 'Please enter Account SID and Auth Token first', 'warning');
            return;
        }
        this.isTesting = true;
        testConnection({
            accountSid: this.accountSid,
            authToken:  this.authToken
        })
            .then(result => {
                if (result === 'Success') {
                    this.showToast('Success', 'Credentials are valid!', 'success');
                } else {
                    this.showToast('Error', result, 'error');
                }
            })
            .catch(error => {
                this.showToast('Error', 'Test failed: ' + error.body.message, 'error');
            })
            .finally(() => {
                this.isTesting = false;
            });
    }

    // ─── Save Credentials Only ──────────────────────────────
    handleSave() {
        if (!this.accountSid || !this.authToken) {
            this.showToast('Warning', 'Account SID and Auth Token are required', 'warning');
            return;
        }

        let waNumber = this.whatsAppNumber.trim();
        if (waNumber && !waNumber.startsWith('whatsapp:')) {
            waNumber = 'whatsapp:' + waNumber;
        }

        this.isLoading = true;
        saveSettings({
            accountSid:     this.accountSid,
            authToken:      this.authToken,
            whatsAppNumber: waNumber,
            smsNumber:      this.smsNumber
        })
            .then(() => {
                this.showToast('Success', 'Settings saved successfully!', 'success');
            })
            .catch(error => {
                this.showToast('Error', 'Failed to save: ' + error.body.message, 'error');
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    // ─── Save Objects Only ──────────────────────────────────
    handleSaveObjects() {
        const objectsToSave = this.selectedObjects.length > 0
            ? this.selectedObjects
            : [];

        this.isObjectsSaving = true;
        saveSettingsWithObjects({
            accountSid:      '',
            authToken:       '',
            whatsAppNumber:  '',
            smsNumber:       '',
            selectedObjects: objectsToSave
        })
            .then(() => {
                this.showToast('Success', 'Objects saved successfully!', 'success');
                this.loadSettings();
            })
            .catch(error => {
                this.showToast('Error', 'Failed to save objects: ' + error.body.message, 'error');
            })
            .finally(() => {
                this.isObjectsSaving = false;
            });
    }

    // ─── Refresh ────────────────────────────────────────────
    handleRefresh() {
        this.loadSettings();
        this.loadObjects();
    }

    // ─── Toast ──────────────────────────────────────────────
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    // ─── Getters ────────────────────────────────────────────
    get passwordInputType()  { return this.showPassword ? 'text' : 'password'; }
    get passwordIconName()   { return this.showPassword ? 'utility:hide' : 'utility:preview'; }
    get isTestDisabled()     { return this.isTesting || !this.accountSid || !this.authToken; }
    get isSaveDisabled()     { return this.isLoading  || !this.accountSid || !this.authToken; }
    get objectSaveLabel()    { return this.isObjectsSaving ? 'Saving...' : 'Save Objects'; }
}