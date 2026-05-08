import { LightningElement, track, wire, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import { NavigationMixin } from 'lightning/navigation';

import getAllObjects from '@salesforce/apex/TemplateManagerController.getAllObjects';
import getObjectFields from '@salesforce/apex/TemplateManagerController.getObjectFields';
import getParentObjects from '@salesforce/apex/TemplateManagerController.getParentObjects';
import saveTemplate from '@salesforce/apex/TemplateManagerController.saveTemplate';
import getAllTemplates from '@salesforce/apex/TemplateManagerController.getAllTemplates';
import getTemplateById from '@salesforce/apex/TemplateManagerController.getTemplateById';
import deleteTemplate from '@salesforce/apex/TemplateManagerController.deleteTemplate';

// Namespace-safe object API name
const TEMPLATE_OBJECT = 'Template__c';

export default class TemplateManager extends NavigationMixin(LightningElement) {

    @api mode = 'list';
    @api showNewModalByDefault = false;

    @api
    get editRecordId() { return this._editRecordId; }
    set editRecordId(value) {
        this._editRecordId = value;
        if (value) {
            this.isEditPending = true;
            this.editingTemplateId = value;
            this.isDataLoaded = false;
            this.loadTemplateDetails(value);
        }
    }
    _editRecordId = null;

    @api recordId;

    @track showNewModal = false;
    @track showEditModal = false;
    @track showViewModal = false;
    @track editingTemplateId = null;
    @track isEditMode = false;
    @track isDataLoaded = false;
    @track isEditPending = false;

    @track templateName = '';
    @track selectedObject = '';
    @track templateBody = '';
    @track templateDescription = '';
    @track searchTerm = '';

    @track viewTemplateName = '';
    @track viewTemplateObject = '';
    @track viewTemplateBody = '';
    @track viewTemplateCreatedDate = '';
    @track viewTemplateModifiedDate = '';
    @track viewTemplateId = null;

    @track objectOptions = [];
    @track templates = [];
    @track displayedTemplates = [];

    @track isLoadingObjects = false;
    @track isLoadingTemplates = false;
    @track showFieldsPanel = false;

    @track pane1Fields = [];
    @track parentObjectsRaw = [];
    @track isLoadingFields = false;

    @track pane2Fields = [];
    @track pane2ParentsRaw = [];
    @track isLoadingPane2 = false;
    @track pane2Label = '';
    @track selectedPane1ParentKey = null;
    @track selectedPane1ParentLookup = '';

    @track pane3Fields = [];
    @track isLoadingPane3 = false;
    @track pane3Label = '';
    @track selectedPane2ParentKey = null;
    @track selectedPane2ParentLookup = '';

    @track selectedFieldValues = [];

    @track pageSize = 10;
    @track pageSizeValue = '10';
    @track currentPage = 1;
    @track totalPages = 1;

    @track _originalTemplateName = '';
    @track _originalTemplateBody = '';
    @track _originalTemplateDescription = '';
    @track hasChanges = false;

    wiredTemplatesResult;

    
    columns = [
        {
            label: 'Template Name', fieldName: 'Name', type: 'button', wrapText: true,
            typeAttributes: { label: { fieldName: 'Name' }, name: 'viewTemplate', variant: 'base' }
        },
        { label: 'Related Object', fieldName: 'Related_Object__c', type: 'text', wrapText: true },
        {
            label: 'Created Date', fieldName: 'CreatedDate', type: 'date',
            typeAttributes: { year: 'numeric', month: 'short', day: '2-digit' }
        },
        {
            type: 'action',
            typeAttributes: { rowActions: [{ label: 'Edit', name: 'edit' }, { label: 'Delete', name: 'delete' }] }
        }
    ];

    connectedCallback() {
        this.loadObjects();
        this.loadTemplates();
        if (this.mode === 'new' || this.showNewModalByDefault) {
            this.resetForm();
            this.isDataLoaded = true;
            this.showNewModal = true;
        }
    }

    renderedCallback() {
        const textarea = this.template.querySelector('.native-textarea');
        if (textarea && textarea.value !== this.templateBody) {
            textarea.value = this.templateBody || '';
        }
    }

    @wire(getAllTemplates)
    wiredTemplates(result) {
        this.wiredTemplatesResult = result;
        if (result.data) {
            this.templates = result.data;
            this.updatePagination();
            this.isLoadingTemplates = false;
        } else if (result.error) {
            this.showToast('Error', this.getErrorMessage(result.error), 'error');
            this.isLoadingTemplates = false;
        }
    }

    // ===========================
    // PAGINATION
    // ===========================
    updatePagination() {
        const totalRecords = this.templates.length;
        this.totalPages = Math.ceil(totalRecords / this.pageSize);
        if (this.currentPage > this.totalPages && this.totalPages > 0) this.currentPage = this.totalPages;
        if (this.currentPage < 1) this.currentPage = 1;
        const startIndex = (this.currentPage - 1) * this.pageSize;
        this.displayedTemplates = this.templates.slice(startIndex, startIndex + this.pageSize);
    }

    get hasPagination() { return this.totalPages > 1; }
    get isFirstPage() { return this.currentPage === 1; }
    get isLastPage() { return this.currentPage === this.totalPages; }

    get pageInfo() {
        if (this.templates.length === 0) return 'Showing 0 of 0';
        const start = (this.currentPage - 1) * this.pageSize + 1;
        const end = Math.min(this.currentPage * this.pageSize, this.templates.length);
        return `Showing ${start}-${end} of ${this.templates.length}`;
    }

    get pageNumbers() {
        const pages = [];
        const maxVisible = 5;
        let startPage = Math.max(1, this.currentPage - Math.floor(maxVisible / 2));
        let endPage = Math.min(this.totalPages, startPage + maxVisible - 1);
        if (endPage - startPage < maxVisible - 1) startPage = Math.max(1, endPage - maxVisible + 1);
        for (let i = startPage; i <= endPage; i++) {
            pages.push({ number: i, isActive: i === this.currentPage, class: i === this.currentPage ? 'page-number active' : 'page-number' });
        }
        return pages;
    }

    get pageSizeOptions() {
        return [
            { label: '5', value: '5' }, { label: '10', value: '10' },
            { label: '25', value: '25' }, { label: '50', value: '50' }, { label: '100', value: '100' }
        ];
    }

    handleFirstPage() { this.currentPage = 1; this.updatePagination(); }
    handlePreviousPage() { if (this.currentPage > 1) { this.currentPage--; this.updatePagination(); } }
    handleNextPage() { if (this.currentPage < this.totalPages) { this.currentPage++; this.updatePagination(); } }
    handleLastPage() { this.currentPage = this.totalPages; this.updatePagination(); }
    handlePageClick(event) {
        const pageNumber = parseInt(event.target.dataset.page, 10);
        if (pageNumber && pageNumber !== this.currentPage) { this.currentPage = pageNumber; this.updatePagination(); }
    }
    handlePageSizeChange(event) {
        this.pageSizeValue = event.detail.value;
        this.pageSize = parseInt(event.detail.value, 10);
        this.currentPage = 1;
        this.updatePagination();
    }

    get hasTemplates() { return this.displayedTemplates && this.displayedTemplates.length > 0; }

    get shouldShowList() {
        if (this.isEditPending) return false;
        return !this.showNewModal && !this.showEditModal && !this.showViewModal;
    }

    get fieldsToggleIcon() { return this.showFieldsPanel ? 'utility:chevronup' : 'utility:chevrondown'; }
    toggleFieldsPanel() { this.showFieldsPanel = !this.showFieldsPanel; }

    // ===========================
    // LOAD DATA
    // ===========================
    loadObjects() {
        this.isLoadingObjects = true;
        getAllObjects()
            .then(result => {
                this.objectOptions = result
                    .map(obj => ({ label: obj.label, value: obj.value }))
                    .sort((a, b) => a.label.localeCompare(b.label));
                this.isLoadingObjects = false;
            })
            .catch(error => { this.showToast('Error', this.getErrorMessage(error), 'error'); this.isLoadingObjects = false; });
    }

    loadTemplates() {
        this.isLoadingTemplates = true;
        getAllTemplates()
            .then(result => { this.templates = result; this.updatePagination(); this.isLoadingTemplates = false; })
            .catch(error => { this.showToast('Error', this.getErrorMessage(error), 'error'); this.isLoadingTemplates = false; });
    }

    loadPane1(objectApiName) {
        if (!objectApiName) { this.pane1Fields = []; this.parentObjectsRaw = []; return; }
        this.isLoadingFields = true;
        this.pane1Fields = [];
        this.parentObjectsRaw = [];

        Promise.all([
            getObjectFields({ objectApiName }),
            getParentObjects({ objectApiName })
        ])
        .then(([fields, parents]) => {
            const regularFields = fields
                .map(f => ({
                    key: `field__${f.value}`,
                    label: f.label,
                    value: f.value,
                    isParent: false,
                    itemType: 'field'
                }))
                .sort((a, b) => a.label.localeCompare(b.label));

            const parentStubs = parents
                .map(p => ({
                    key: `parent__${p.lookupField}`,
                    label: p.label + ' ›',
                    value: p.value,
                    isParent: true,
                    itemType: 'parent',
                    parentApiName: p.value,
                    lookupField: p.lookupField,
                    relationshipName: p.relationshipName
                }))
                .sort((a, b) => a.label.localeCompare(b.label));

            this.pane1Fields = [...regularFields, ...parentStubs]
                .sort((a, b) => a.label.localeCompare(b.label));
            this.parentObjectsRaw = parents;
            this.isLoadingFields = false;
        })
        .catch(error => {
            this.showToast('Error', this.getErrorMessage(error), 'error');
            this.isLoadingFields = false;
        });
    }

    loadPane2(parentApiName, pane2Label, lookupChain, relationshipChain) {
        this.isLoadingPane2 = true;
        this.pane2Fields = [];
        this.pane2ParentsRaw = [];
        this.pane2Label = pane2Label;
        this.pane3Fields = [];
        this.pane3Label = '';
        this.selectedPane2ParentKey = null;

        Promise.all([
            getObjectFields({ objectApiName: parentApiName }),
            getParentObjects({ objectApiName: parentApiName })
        ])
        .then(([fields, parents]) => {
            const regularFields = fields
                .map(f => ({
                    key: `p2field__${lookupChain}__${f.value}`,
                    label: f.label,
                    value: f.value,
                    isParent: false,
                    itemType: 'field',
                    mergeKey: `{${this.selectedObject}.${relationshipChain}.${f.value}}`
                }))
                .sort((a, b) => a.label.localeCompare(b.label));

            const parentStubs = parents
                .map(p => ({
                    key: `p2parent__${lookupChain}__${p.lookupField}`,
                    label: p.label + ' ›',
                    value: p.value,
                    isParent: true,
                    itemType: 'parent',
                    parentApiName: p.value,
                    lookupField: p.lookupField,
                    relationshipName: p.relationshipName,
                    level2RelChain: `${relationshipChain}.${p.relationshipName}`,
                    level2LookupChain: `${lookupChain}__${p.lookupField}`
                }))
                .sort((a, b) => a.label.localeCompare(b.label));

            this.pane2Fields = [...regularFields, ...parentStubs]
                .sort((a, b) => a.label.localeCompare(b.label));
            this.pane2ParentsRaw = parents;
            this._pane2RelChain = relationshipChain;
            this._pane2LookupChain = lookupChain;
            this.isLoadingPane2 = false;
        })
        .catch(error => {
            this.showToast('Error', this.getErrorMessage(error), 'error');
            this.isLoadingPane2 = false;
        });
    }

    loadPane3(parentApiName, pane3Label, fullRelChain) {
        this.isLoadingPane3 = true;
        this.pane3Fields = [];
        this.pane3Label = pane3Label;

        getObjectFields({ objectApiName: parentApiName })
            .then(fields => {
                this.pane3Fields = fields
                    .map(f => ({
                        key: `p3field__${fullRelChain}__${f.value}`,
                        label: f.label,
                        value: f.value,
                        isParent: false,
                        itemType: 'field',
                        mergeKey: `{${this.selectedObject}.${fullRelChain}.${f.value}}`
                    }))
                    .sort((a, b) => a.label.localeCompare(b.label));
                this.isLoadingPane3 = false;
            })
            .catch(error => {
                this.showToast('Error', this.getErrorMessage(error), 'error');
                this.isLoadingPane3 = false;
            });
    }

    get showPane2() { return this.selectedPane1ParentKey !== null; }
    get showPane3() { return this.selectedPane2ParentKey !== null; }

    _applyFilter(items) {
        if (!this.searchTerm) return items;
        const s = this.searchTerm.toLowerCase();
        return items.filter(i => i.label.toLowerCase().includes(s));
    }

    get filteredPane1Items() {
        return this._applyFilter(this.pane1Fields).map(item => ({ ...item, rowClass: this._getPane1RowClass(item) }));
    }

    get filteredPane2Items() {
        return this._applyFilter(this.pane2Fields).map(item => ({ ...item, rowClass: this._getPane2RowClass(item) }));
    }

    get filteredPane3Items() {
        return this._applyFilter(this.pane3Fields).map(item => ({ ...item, rowClass: this._getPane3RowClass(item) }));
    }

    _getPane1RowClass(item) {
        let cls = 'picker-row';
        if (item.isParent && item.key === this.selectedPane1ParentKey) cls += ' active-parent';
        else if (!item.isParent && this.selectedFieldValues.includes(`{${this.selectedObject}.${item.value}}`)) cls += ' selected';
        return cls;
    }

    _getPane2RowClass(item) {
        let cls = 'picker-row';
        if (item.isParent && item.key === this.selectedPane2ParentKey) cls += ' active-parent';
        else if (!item.isParent && this.selectedFieldValues.includes(item.mergeKey)) cls += ' selected';
        return cls;
    }

    _getPane3RowClass(item) {
        let cls = 'picker-row';
        if (this.selectedFieldValues.includes(item.mergeKey)) cls += ' selected';
        return cls;
    }

    handlePane1Click(event) {
        const itemType = event.currentTarget.dataset.type;
        const key = event.currentTarget.dataset.key;
        const value = event.currentTarget.dataset.value;

        if (itemType === 'parent') {
            this.selectedPane1ParentKey = key;
            this.selectedPane2ParentKey = null;
            this.pane3Fields = [];
            this.pane3Label = '';
            const stub = this.pane1Fields.find(f => f.key === key);
            if (!stub) return;
            this.loadPane2(stub.value, stub.label.replace(' ›', ''), stub.lookupField, stub.relationshipName);
        } else {
            const mergeKey = `{${this.selectedObject}.${value}}`;
            this._toggleSelection(mergeKey, key);
        }
    }

    handlePane2Click(event) {
        const itemType = event.currentTarget.dataset.type;
        const key = event.currentTarget.dataset.key;

        if (itemType === 'parent') {
            this.selectedPane2ParentKey = key;
            const stub = this.pane2Fields.find(f => f.key === key);
            if (!stub) return;
            this.loadPane3(stub.value, stub.label.replace(' ›', ''), stub.level2RelChain);
        } else {
            const item = this.pane2Fields.find(f => f.key === key);
            if (item) this._toggleSelection(item.mergeKey, key);
        }
    }

    handlePane3Click(event) {
        const key = event.currentTarget.dataset.key;
        const item = this.pane3Fields.find(f => f.key === key);
        if (item) this._toggleSelection(item.mergeKey, key);
    }

    _toggleSelection(mergeKey, _key) {
        if (this.selectedFieldValues.includes(mergeKey)) {
            this.selectedFieldValues = this.selectedFieldValues.filter(v => v !== mergeKey);
        } else {
            this.selectedFieldValues = [...this.selectedFieldValues, mergeKey];
        }
    }

    get hasSelectedFields() { return this.selectedFieldValues.length > 0; }

    get selectedFieldChips() {
        return this.selectedFieldValues.map(v => ({ key: v, label: v }));
    }

    handleRemoveChip(event) {
        const key = event.currentTarget.dataset.key;
        this.selectedFieldValues = this.selectedFieldValues.filter(v => v !== key);
    }

    get isInsertDisabled() { return this.selectedFieldValues.length === 0; }

    handleInsertFields() {
        if (this.selectedFieldValues.length === 0) {
            this.showToast('Warning', 'Please select at least one field', 'warning');
            return;
        }
        const mergeText = '\n' + this.selectedFieldValues.join(' ') + ' ';
        this.templateBody = (this.templateBody || '') + mergeText;
        const textarea = this.template.querySelector('.native-textarea');
        if (textarea) textarea.value = this.templateBody;
        this.selectedFieldValues = [];
        this.checkForChanges();
        this.showToast('Success', 'Fields inserted successfully', 'success');
    }

    handleClearSelection() {
        this.selectedFieldValues = [];
        this.showToast('Success', 'Selection cleared', 'success');
    }

    get showFields() { return this.selectedObject && this.selectedObject.length > 0; }

    get isSaveDisabled() {
        if (!this.templateName || !this.selectedObject || !this.templateBody) return true;
        if (this.isEditMode) return !this.hasChanges;
        return false;
    }

    get characterCount() { return this.templateBody ? this.templateBody.length : 0; }

    checkForChanges() {
        if (!this.isEditMode) return;
        this.hasChanges =
            this.templateName !== this._originalTemplateName ||
            (this.templateBody || '') !== (this._originalTemplateBody || '') ||
            (this.templateDescription || '') !== (this._originalTemplateDescription || '');
    }

    handleNewTemplate() { this.resetForm(); this.isDataLoaded = true; this.showNewModal = true; }
    handleTemplateNameChange(event) { this.templateName = event.target.value; this.checkForChanges(); }
    handleDescriptionChange(event) { this.templateDescription = event.target.value; this.checkForChanges(); }
    handleSearchChange(event) { this.searchTerm = event.target.value; }

    handleObjectChange(event) {
        this.selectedObject = event.detail.value;
        this.selectedFieldValues = [];
        this.searchTerm = '';
        this.showFieldsPanel = false;
        this._resetPickerState();
        if (this.selectedObject) {
            this.loadPane1(this.selectedObject);
        }
    }

    handleTemplateBodyChange(event) {
        this.templateBody = event.target.value;
        if (this.templateBody.length > 32768) this.showToast('Warning', 'Template exceeds 32,768 characters', 'warning');
        this.checkForChanges();
    }

    _resetPickerState() {
        this.pane1Fields = [];
        this.pane2Fields = [];
        this.pane3Fields = [];
        this.pane2Label = '';
        this.pane3Label = '';
        this.selectedPane1ParentKey = null;
        this.selectedPane2ParentKey = null;
        this.parentObjectsRaw = [];
        this.pane2ParentsRaw = [];
        this.isLoadingPane2 = false;
        this.isLoadingPane3 = false;
        this._pane2RelChain = null;
        this._pane2LookupChain = null;
    }

    handleRowAction(event) {
        const action = event.detail.action;
        const row = event.detail.row;
        if (action.name === 'viewTemplate') { this.showViewModal = true; this.loadTemplateForView(row.Id); return; }
        switch (action.name) {
            case 'edit':
                this.isDataLoaded = false;
                this.showNewModal = false;
                this.showEditModal = false;
                this.isEditPending = true;
                this.showFieldsPanel = false;
                this.loadTemplateDetails(row.Id);
                break;
            case 'delete':
                if (confirm(`Delete "${row.Name}"?`)) {
                    deleteTemplate({ templateId: row.Id })
                        .then(() => { this.showToast('Success', 'Template deleted', 'success'); return refreshApex(this.wiredTemplatesResult); })
                        .catch(error => { this.showToast('Error', this.getErrorMessage(error), 'error'); });
                }
                break;
        }
    }

    loadTemplateForView(templateId) {
        getTemplateById({ templateId })
            .then(result => {
                if (result) {
                    this.viewTemplateId = result.Id;
                    this.viewTemplateName = result.Name;
                    
                    this.viewTemplateObject = result.Related_Object__c;
                    this.viewTemplateBody = result.Template_Body__c;
                    this.viewTemplateCreatedDate = this.formatDate(result.CreatedDate);
                    this.viewTemplateModifiedDate = this.formatDate(result.LastModifiedDate);
                }
            })
            .catch(error => { this.showToast('Error', this.getErrorMessage(error), 'error'); });
    }

    handleCloseViewModal() {
        this.showViewModal = false;
        this.viewTemplateId = null;
        this.viewTemplateName = '';
        this.viewTemplateObject = '';
        this.viewTemplateBody = '';
    }

    handleEditFromView() {
        if (this.viewTemplateId) {
            this.showViewModal = false;
            this.showEditModal = false;
            this.isDataLoaded = false;
            this.isEditPending = true;
            this.showFieldsPanel = false;
            this.loadTemplateDetails(this.viewTemplateId);
        }
    }

    loadTemplateDetails(templateId) {
        getTemplateById({ templateId })
            .then(result => {
                if (result) {
                    this.templateName = result.Name;
                    
                    this.selectedObject = result.Related_Object__c;
                    this.templateBody = result.Template_Body__c;
                    this.templateDescription = result.Description__c || '';
                    this.editingTemplateId = templateId;
                    this._originalTemplateName = result.Name;
                    this._originalTemplateBody = result.Template_Body__c;
                    this._originalTemplateDescription = result.Description__c || '';
                    this.hasChanges = false;
                    this.isEditMode = true;
                    this.isDataLoaded = true;
                    this.isEditPending = false;
                    this.showEditModal = true;

                    if (result.Related_Object__c) {
                        this.loadPane1(result.Related_Object__c);
                    }
                }
            })
            .catch(error => {
                this.showToast('Error', this.getErrorMessage(error), 'error');
                this.isDataLoaded = true;
                this.isEditPending = false;
                this.showEditModal = false;
            });
    }

    handleSave() {
        if (!this.templateName || !this.selectedObject || !this.templateBody) {
            this.showToast('Error', 'Fill all required fields', 'error');
            return;
        }
        saveTemplate({
            templateId: this.editingTemplateId || null,
            templateName: this.templateName.trim(),
            relatedObject: this.selectedObject,
            templateBody: this.templateBody.trim(),
            templateDescription: this.templateDescription ? this.templateDescription.trim() : ''
        })
        .then(() => {
            this.showToast('Success', this.editingTemplateId ? 'Template updated!' : 'Template created!', 'success');
            
            setTimeout(() => { window.location.href = `/lightning/o/${TEMPLATE_OBJECT}/list?filterName=Recent`; }, 1000);
        })
        .catch(error => { this.showToast('Error', this.getErrorMessage(error), 'error'); });
    }

    handleCancel() {
        if (this.templateName || this.templateBody) {
            if (confirm('Discard changes?')) this.navigateToTemplateList();
        } else {
            this.navigateToTemplateList();
        }
    }

    
    navigateToTemplateList() { window.location.href = `/lightning/o/${TEMPLATE_OBJECT}/list`; }

    resetForm() {
        this.templateName = '';
        this.selectedObject = '';
        this.templateBody = '';
        this.templateDescription = '';
        this.searchTerm = '';
        this.selectedFieldValues = [];
        this.editingTemplateId = null;
        this.isEditMode = false;
        this.isDataLoaded = false;
        this.isEditPending = false;
        this.showNewModal = false;
        this.showEditModal = false;
        this.showFieldsPanel = false;
        this._originalTemplateName = '';
        this._originalTemplateBody = '';
        this._originalTemplateDescription = '';
        this.hasChanges = false;
        this._resetPickerState();
    }

    formatDate(dateString) {
        if (!dateString) return '';
        return new Date(dateString).toLocaleString('en-US', { year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' });
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: 'dismissable' }));
    }

    getErrorMessage(error) { return error?.body?.message || error?.message || 'Unknown error'; }
}