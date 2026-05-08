import { LightningElement, api, track, wire } from 'lwc';
import { getObjectInfo } from 'lightning/uiObjectInfoApi';
import getContactPhonesWithUnread from '@salesforce/apex/ContactMessageController.getContactPhonesWithUnread';
import getChatMessages from '@salesforce/apex/ContactMessageController.getChatMessages';
import sendMessage from '@salesforce/apex/ContactMessageController.sendMessage';
import deleteMessage from '@salesforce/apex/ContactMessageController.deleteMessage';
import getDeletePermissions from '@salesforce/apex/ContactMessageController.getDeletePermissions';
import markMessagesAsRead from '@salesforce/apex/ContactMessageController.markMessagesAsRead';
import getTemplatesForObject from '@salesforce/apex/ContactMessageController.getTemplatesForObject';
import replaceMergeFields from '@salesforce/apex/ContactMessageController.replaceMergeFields';
import retryMessage from '@salesforce/apex/ContactMessageController.retryMessage';
import canRetryMessage from '@salesforce/apex/ContactMessageController.canRetryMessage';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import getAccessPermissions from '@salesforce/apex/ContactMessageController.getAccessPermissions';
import getMessageStatus from '@salesforce/apex/ContactMessageController.getMessageStatus';

export default class ContactMessageSender extends LightningElement {
    @api recordId;
    @api objectApiName;

    @track phoneOptions = [];
    @track allChatMessages = {};
    @track selectedPhone = '';
    @track selectedPhoneLabel = '';
    @track manualMessage = '';
    @track messageType = 'SMS';
    @track activeTab = 'sms';

    @track smsUnreadCount = 0;
    @track whatsappUnreadCount = 0;

    @track canDeleteReceived = false;
    @track canDeleteSent = false;
    @track canRetry = false;

    @track templateOptions = [];
    @track selectedTemplateId = '';
    @track isLoadingTemplate = false;
    @track templatePreview = '';
    @track hasPreview = false;

    @track activeTooltipId = null;
    @track canSend = false;
    @track canView = false;
    @track hasNoPermission = false;

    objectLabel = '';

    lastMessageMap = {};
    lastKnownPhoneData = {};
    lastKnownUnreadCounts = {};
    lastKnownMessages = {};
    cachedCurrentMessages = [];
    lastSelectedPhone = '';
    lastActiveTab = '';

    refreshInterval;
    userScrolled = false;
    lastMessageCount = 0;
    hasTriedReload = false;

    REFRESH_INTERVAL = 2000;
    // ✅ CHANGED: Minimum phone digit length for international support
    MIN_PHONE_LENGTH = 7;
    SCROLL_DELAY = 100;
    RELOAD_DELAY = 500;
    PREVIEW_LENGTH = 30;

    @wire(getObjectInfo, { objectApiName: '$objectApiName' })
    wiredObjectInfo({ data, error }) {
        if (data) {
            this.objectLabel = data.label;
        } else if (error) {
            console.error('Error fetching object info:', error);
            this.objectLabel = 'Record';
        }
    }

    connectedCallback() {
        if (!this.recordId) return;
        this.checkAccessPermissions();
        this.checkDeletePermission();
        this.checkRetryPermission();
        setTimeout(() => this.attachScrollListener(), this.RELOAD_DELAY);
        this.boundCloseTooltip = this.closeTooltip.bind(this);
        document.addEventListener('click', this.boundCloseTooltip);
    }

    disconnectedCallback() {
        this.stopAutoRefresh();
        this.removeScrollListener();
        document.removeEventListener('click', this.boundCloseTooltip);
    }

    renderedCallback() {
        if (!this.phoneOptions || this.phoneOptions.length === 0) {
            if (!this.hasTriedReload) {
                this.hasTriedReload = true;
                setTimeout(() => { this.loadPhonesAndMessages(); }, 1000);
            }
        } else {
            this.hasTriedReload = false;
        }
    }

    // ============================================
    // TOOLTIP HANDLERS
    // ============================================

    handleFailedIconClick(event) {
        event.stopPropagation();
        const msgId = event.currentTarget.dataset.msgId;
        if (this.activeTooltipId === msgId) {
            this.activeTooltipId = null;
        } else {
            this.activeTooltipId = msgId;
        }
        this.cachedCurrentMessages = this.cachedCurrentMessages.map(msg => ({
            ...msg,
            showTooltip: !msg.isDateSeparator && msg.id === this.activeTooltipId
        }));
    }

    closeTooltip() {
        if (this.activeTooltipId !== null) {
            this.activeTooltipId = null;
            this.cachedCurrentMessages = this.cachedCurrentMessages.map(msg => ({
                ...msg,
                showTooltip: false
            }));
        }
    }

    // ============================================
    // RETRY
    // ============================================

    checkRetryPermission() {
        canRetryMessage()
            .then(result => { this.canRetry = result; })
            .catch(() => { this.canRetry = false; });
    }

    handleRetry(event) {
        event.stopPropagation();
        const messageId = event.currentTarget.dataset.messageId;
        if (!messageId) return;

        retryMessage({ messageId })
            .then(() => {
                this.showToast('Retrying...', 'Your message is being sent again.', 'info');
                // ✅ pollStatus same messageId se — Apex same record update karta hai
                this.pollStatus(messageId);
            })
            .catch(err => {
                this.handleError('Retry error:', err, 'Retry failed');
            });
    }

    // ============================================
    // PERMISSIONS
    // ============================================

    checkAccessPermissions() {
        getAccessPermissions()
            .then(result => {
                this.canSend = result.canSend || false;
                this.canView = result.canView || false;
                this.hasNoPermission = !this.canSend && !this.canView;

                if (this.canView || this.canSend) {
                    this.loadPhonesAndMessages();
                    this.loadTemplates();
                    this.startAutoRefresh();
                }
            })
            .catch(() => {
                this.hasNoPermission = true;
            });
    }

    checkDeletePermission() {
        getDeletePermissions()
            .then(result => {
                this.canDeleteReceived = result.canDeleteReceived || false;
                this.canDeleteSent = result.canDeleteSent || false;
            })
            .catch(error => {
                this.canDeleteReceived = false;
                this.canDeleteSent = false;
                console.error('Error checking delete permissions:', error);
            });
    }

    // ============================================
    // TEMPLATES
    // ============================================

    loadTemplates() {
        if (!this.recordId) return;
        getTemplatesForObject({ recordId: this.recordId })
            .then(templates => {
                if (!templates || templates.length === 0) {
                    this.templateOptions = [];
                    return;
                }
                this.templateOptions = [
                    { label: '-- Select Template --', value: '' },
                    ...templates.map(t => ({
                        label: t.templateName,
                        value: t.templateId,
                        body: t.templateBody
                    }))
                ];
            })
            .catch(error => {
                console.error('Error loading templates:', error);
                this.templateOptions = [];
            });
    }

    handleTemplateChange(event) {
        const selectedId = event.detail.value;
        this.selectedTemplateId = selectedId;

        if (!selectedId) {
            this.templatePreview = '';
            this.hasPreview = false;
            return;
        }

        const template = this.templateOptions.find(t => t.value === selectedId);
        if (!template || !template.body) {
            this.showToast('Error', 'Template body not found', 'error');
            return;
        }

        this.isLoadingTemplate = true;
        this.hasPreview = false;

        replaceMergeFields({ recordId: this.recordId, templateBody: template.body })
            .then(replacedText => {
                this.templatePreview = replacedText;
                this.hasPreview = true;
                this.isLoadingTemplate = false;
            })
            .catch(error => {
                console.error('Error generating preview:', error);
                this.isLoadingTemplate = false;
                this.hasPreview = false;
                this.handleError('Template preview error:', error, 'Failed to generate preview');
            });
    }

    handleUseTemplate() {
        if (!this.templatePreview) {
            this.showToast('Error', 'No preview available', 'error');
            return;
        }
        this.manualMessage = this.templatePreview;
        this.showToast('Success', 'Template inserted into message box', 'success');
    }

    // ============================================
    // AUTO REFRESH
    // ============================================

    startAutoRefresh() {
        this.stopAutoRefresh();
        this.refreshInterval = setInterval(() => {
            this.loadPhonesAndMessages();
        }, this.REFRESH_INTERVAL);
    }

    stopAutoRefresh() {
        if (this.refreshInterval) {
            clearInterval(this.refreshInterval);
            this.refreshInterval = null;
        }
    }

    // ============================================
    // LOAD DATA
    // ============================================

    loadPhonesAndMessages() {
        if (!this.recordId) return;

        getContactPhonesWithUnread({ recordId: this.recordId })
            .then(data => {
                const phonesChanged = JSON.stringify(data.phones) !== JSON.stringify(this.lastKnownPhoneData);
                const unreadChanged = JSON.stringify(data.unreadCounts) !== JSON.stringify(this.lastKnownUnreadCounts);

                if (phonesChanged || unreadChanged) {
                    this.lastKnownPhoneData = data.phones || {};
                    this.lastKnownUnreadCounts = data.unreadCounts || {};
                    this.buildPhoneOptions(data.phones || {}, data.unreadCounts || {});
                    this.selectDefaultPhone();
                }
            })
            .catch(err => {
                console.error('Phone load error:', err);
            });

        this.loadAllMessages();
    }

    arePhoneOptionsSame(oldList, newList) {
        if (!oldList || oldList.length !== newList.length) return false;
        for (let i = 0; i < oldList.length; i++) {
            if (
                oldList[i].value !== newList[i].value ||
                oldList[i].unreadCount !== newList[i].unreadCount ||
                oldList[i].lastMessage !== newList[i].lastMessage ||
                oldList[i].hasUnread !== newList[i].hasUnread ||
                oldList[i].isActive !== newList[i].isActive ||
                oldList[i].smsUnreadCount !== newList[i].smsUnreadCount ||
                oldList[i].whatsappUnreadCount !== newList[i].whatsappUnreadCount
            ) return false;
        }
        return true;
    }

    areMessagesSame(oldMessages, newMessages) {
        if (!oldMessages || !newMessages) return false;
        if (oldMessages.length !== newMessages.length) return false;
        for (let i = 0; i < oldMessages.length; i++) {
            const old = oldMessages[i];
            const newMsg = newMessages[i];
            if (old.isDateSeparator !== newMsg.isDateSeparator) return false;
            if (old.isDateSeparator) {
                if (old.id !== newMsg.id || old.dateLabel !== newMsg.dateLabel) return false;
            } else {
                if (old.id !== newMsg.id ||
                    old.text !== newMsg.text ||
                    old.isRead !== newMsg.isRead ||
                    old.messageStatus !== newMsg.messageStatus ||
                    old.time !== newMsg.time ||
                    old.isQueued !== newMsg.isQueued ||
                    old.isSent !== newMsg.isSent ||
                    old.isDelivered !== newMsg.isDelivered ||
                    old.isReadConfirmed !== newMsg.isReadConfirmed ||
                    old.isWhatsApp !== newMsg.isWhatsApp ||
                    old.isFailed !== newMsg.isFailed) return false;
            }
        }
        return true;
    }

    // ✅ CHANGED: cleanPhoneNumber — international support
    // Removes spaces, dashes, brackets only
    // Preserves + and country code
    // Accepts any number with 7+ digits
    cleanPhoneNumber(phone) {
        if (!phone) return null;
        // Remove spaces, dashes, brackets
        let clean = phone.replace(/[\s\-\(\)]/g, '');
        // Remove anything that is not a digit or leading +
        clean = clean.replace(/(?!^\+)[^0-9]/g, '');
        // Get digits only for length check
        const digitsOnly = clean.startsWith('+') ? clean.substring(1) : clean;
        // Must have at least MIN_PHONE_LENGTH digits
        return digitsOnly.length >= this.MIN_PHONE_LENGTH ? clean : null;
    }

    buildPhoneOptions(phoneData, unreadCounts) {
        const options = [];
        const used = new Set();

        for (let key in phoneData) {
            const rawPhone = phoneData[key];
            const cleanPhone = this.cleanPhoneNumber(rawPhone);

            // ✅ CHANGED: Use MIN_PHONE_LENGTH (7) instead of exact 10
            if (cleanPhone && !used.has(cleanPhone)) {
                used.add(cleanPhone);
                const phoneMessages = this.allChatMessages[cleanPhone] || [];
                const channelFilter = this.activeTab === 'sms' ? 'SMS' : 'WhatsApp';
                const channelUnreadCount = phoneMessages.filter(m =>
                    !m.isDateSeparator && m.direction === 'Received' && !m.isRead && m.channel === channelFilter
                ).length;
                const cacheKey = `${cleanPhone}-${this.activeTab}`;
                const lastMsg = this.lastMessageMap[cacheKey] || this.getLastMessagePreview(cleanPhone);

                options.push({
                    label: `${key} - ${rawPhone}`,
                    value: cleanPhone,
                    lastMessage: lastMsg,
                    unreadCount: channelUnreadCount,
                    hasUnread: channelUnreadCount > 0,
                    isActive: this.selectedPhone === cleanPhone,
                    smsUnreadCount: 0,
                    whatsappUnreadCount: 0
                });
            }
        }

        if (!this.arePhoneOptionsSame(this.phoneOptions, options)) {
            this.phoneOptions = options;
        }
    }

    selectDefaultPhone() {
        if (this.phoneOptions.length > 0 && !this.selectedPhone) {
            this.selectedPhone = this.phoneOptions[0].value;
            this.selectedPhoneLabel = this.phoneOptions[0].label;
            this.phoneOptions = this.phoneOptions.map(p => ({
                ...p,
                isActive: p.value === this.selectedPhone
            }));
            if (Object.keys(this.allChatMessages).length > 0) {
                this.updateCachedCurrentMessages();
            }
        }
    }

    loadAllMessages() {
        getChatMessages({ recordId: this.recordId })
            .then(data => {
                const messagesByPhone = this.groupMessagesByPhone(data || []);
                const messagesChanged = this.hasMessagesChanged(this.lastKnownMessages, messagesByPhone);

                if (messagesChanged) {
                    this.lastKnownMessages = messagesByPhone;
                    this.allChatMessages = { ...messagesByPhone };
                    this.updatePhoneOptionsWithLastMessage();
                    this.calculateChannelWiseUnreadCounts();
                    this.updateCachedCurrentMessages();
                    this.handleAutoScroll();
                    this.markVisibleMessagesAsRead();
                } else if (this.cachedCurrentMessages.length === 0) {
                    this.updateCachedCurrentMessages();
                }
            })
            .catch(err => {
                console.error('Message load error:', err);
            });
    }

    hasMessagesChanged(oldData, newData) {
        const oldPhones = Object.keys(oldData || {}).sort();
        const newPhones = Object.keys(newData || {}).sort();
        if (oldPhones.length !== newPhones.length) return true;
        if (oldPhones.some((phone, i) => phone !== newPhones[i])) return true;
        for (const phone of newPhones) {
            if (!this.areMessagesSame(oldData[phone] || [], newData[phone] || [])) return true;
        }
        return false;
    }

    groupMessagesByPhone(messages) {
        const grouped = {};
        messages.forEach(msg => {
            const phone = msg.phone || 'unknown';
            if (!grouped[phone]) grouped[phone] = [];
            const msgDate = new Date(msg.formattedTime);
            grouped[phone].push({
                id: msg.msgId,
                text: msg.messageText,
                time: this.formatTime(msgDate),
                direction: msg.direction,
                channel: msg.channel,
                reaction: msg.reaction,
                createdDate: msgDate,
                dateLabel: this.getDateLabel(msgDate),
                messageStatus: msg.messageStatus,
                isRead: msg.isRead,
                deliveredAt: msg.deliveredAt,
                readAt: msg.readAt,
                failedReason: msg.failedReason,
                failedReasonShort: this.getShortError(msg.failedReason),
                showTooltip: false,
                isSentByMe: msg.direction === 'Sent',
                isReceived: msg.direction === 'Received',
                isSent: msg.direction === 'Sent',
                isWhatsApp: msg.channel === 'WhatsApp',
                isQueued: msg.messageStatus === 'queued',
                isDelivered: msg.messageStatus === 'delivered',
                isReadConfirmed: msg.messageStatus === 'read',
                isFailed: msg.messageStatus === 'failed'
            });
        });
        for (let phone in grouped) {
            grouped[phone].sort((a, b) => a.createdDate - b.createdDate);
        }
        return grouped;
    }

    calculateChannelWiseUnreadCounts() {
        let smsUnread = 0;
        let whatsappUnread = 0;
        for (let phone in this.allChatMessages) {
            this.allChatMessages[phone].forEach(msg => {
                if (!msg.isDateSeparator && msg.direction === 'Received' && !msg.isRead) {
                    if (msg.channel === 'SMS') smsUnread++;
                    if (msg.channel === 'WhatsApp') whatsappUnread++;
                }
            });
        }
        if (this.smsUnreadCount !== smsUnread) this.smsUnreadCount = smsUnread;
        if (this.whatsappUnreadCount !== whatsappUnread) this.whatsappUnreadCount = whatsappUnread;
    }

    updatePhoneOptionsWithLastMessage() {
        let hasChanges = false;
        const updated = this.phoneOptions.map(phone => {
            const messages = this.allChatMessages[phone.value] || [];
            const actualMessages = messages.filter(m => !m.isDateSeparator);
            const smsUnreadCount = actualMessages.filter(m => m.direction === 'Received' && !m.isRead && m.channel === 'SMS').length;
            const whatsappUnreadCount = actualMessages.filter(m => m.direction === 'Received' && !m.isRead && m.channel === 'WhatsApp').length;
            const channelFilter = this.activeTab === 'sms' ? 'SMS' : 'WhatsApp';
            const currentTabUnreadCount = actualMessages.filter(m => m.direction === 'Received' && !m.isRead && m.channel === channelFilter).length;
            const lastMsg = this.getLastMessagePreview(phone.value);
            const cacheKey = `${phone.value}-${this.activeTab}`;
            if (this.lastMessageMap[cacheKey] !== lastMsg) { this.lastMessageMap[cacheKey] = lastMsg; hasChanges = true; }
            if (phone.unreadCount !== currentTabUnreadCount || phone.smsUnreadCount !== smsUnreadCount || phone.whatsappUnreadCount !== whatsappUnreadCount || phone.lastMessage !== lastMsg) hasChanges = true;
            return {
                ...phone,
                lastMessage: lastMsg,
                isActive: phone.value === this.selectedPhone,
                unreadCount: currentTabUnreadCount,
                hasUnread: currentTabUnreadCount > 0,
                smsUnreadCount,
                whatsappUnreadCount
            };
        });
        if (hasChanges && !this.arePhoneOptionsSame(this.phoneOptions, updated)) {
            this.phoneOptions = updated;
        }
    }

    updateCachedCurrentMessages() {
        if (!this.selectedPhone) { this.cachedCurrentMessages = []; return; }
        const allMessages = this.allChatMessages[this.selectedPhone] || [];
        const channelFilter = this.activeTab === 'sms' ? 'SMS' : 'WhatsApp';
        const channelMessages = allMessages.filter(msg => !msg.isDateSeparator && msg.channel === channelFilter);
        const newMessages = this.addDateSeparators(channelMessages);
        const messagesChanged = !this.areMessagesSame(this.cachedCurrentMessages, newMessages);
        const contextChanged = this.lastSelectedPhone !== this.selectedPhone || this.lastActiveTab !== this.activeTab;
        const cacheEmpty = this.cachedCurrentMessages.length === 0;
        if (messagesChanged || contextChanged || cacheEmpty) {
            this.cachedCurrentMessages = newMessages;
            this.lastSelectedPhone = this.selectedPhone;
            this.lastActiveTab = this.activeTab;
        }
    }

    getShortError(failedReason) {
        if (!failedReason) return 'Message send failed';
        try {
            const jsonStart = failedReason.indexOf('{');
            if (jsonStart !== -1) {
                const parsed = JSON.parse(failedReason.substring(jsonStart));
                if (parsed.message) {
                    let msg = parsed.message;
                    if (msg.includes(' - ')) msg = msg.split(' - ')[0].trim();
                    if (msg.includes(';')) msg = msg.split(';')[0].trim();
                    if (msg.length > 80) msg = msg.substring(0, 80) + '...';
                    return msg + (parsed.status ? ` (${parsed.status})` : '');
                }
            }
        } catch (e) {
            // ignore parse error
        }
        return failedReason.length > 80 ? failedReason.substring(0, 80) + '...' : failedReason;
    }

    getLastMessagePreview(phoneValue) {
        const phoneMessages = this.allChatMessages[phoneValue] || [];
        const channelFilter = this.activeTab === 'sms' ? 'SMS' : 'WhatsApp';
        const actualMessages = phoneMessages.filter(m => !m.isDateSeparator && m.channel === channelFilter);
        if (actualMessages.length > 0) {
            const lastMsg = actualMessages[actualMessages.length - 1];
            const preview = lastMsg.text.substring(0, this.PREVIEW_LENGTH);
            return preview + (lastMsg.text.length > this.PREVIEW_LENGTH ? '...' : '');
        }
        return 'No messages yet';
    }

    markVisibleMessagesAsRead() {
        const currentMessages = this.currentChatMessages.filter(m => !m.isDateSeparator);
        const unreadIds = currentMessages.filter(m => m.direction === 'Received' && !m.isRead).map(m => m.id);
        if (unreadIds.length > 0) {
            this.markMessagesAsReadLocally(unreadIds);
            markMessagesAsRead({ messageIds: unreadIds })
                .then(() => { setTimeout(() => this.loadPhonesAndMessages(), 500); })
                .catch(err => console.error('Mark read error:', err));
        }
    }

    markMessagesAsReadLocally(messageIds) {
        const messageIdSet = new Set(messageIds);
        for (let phone in this.allChatMessages) {
            this.allChatMessages[phone] = this.allChatMessages[phone].map(msg => {
                if (!msg.isDateSeparator && messageIdSet.has(msg.id)) return { ...msg, isRead: true };
                return msg;
            });
        }
        this.cachedCurrentMessages = this.cachedCurrentMessages.map(msg => {
            if (!msg.isDateSeparator && messageIdSet.has(msg.id)) return { ...msg, isRead: true };
            return msg;
        });
        this.calculateChannelWiseUnreadCounts();
        this.updatePhoneOptionsWithLastMessage();
    }

    handleAutoScroll() {
        const currentMessages = this.currentChatMessages.filter(m => !m.isDateSeparator);
        const currentMessageCount = currentMessages.length;
        if (!this.userScrolled || currentMessageCount > this.lastMessageCount) {
            setTimeout(() => this.scrollToBottom(), this.SCROLL_DELAY);
            this.userScrolled = false;
        }
        this.lastMessageCount = currentMessageCount;
    }

    addDateSeparators(messages) {
        const result = [];
        let lastDate = null;
        messages.forEach(msg => {
            const currentDate = this.getDateString(msg.createdDate);
            if (lastDate !== currentDate) {
                result.push({ id: `date-${currentDate}`, isDateSeparator: true, dateLabel: msg.dateLabel });
                lastDate = currentDate;
            }
            result.push(msg);
        });
        return result;
    }

    getDateString(date) {
        return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
    }

    getDateLabel(msgDate) {
        const now = new Date();
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const messageDate = new Date(msgDate.getFullYear(), msgDate.getMonth(), msgDate.getDate());
        const diffDays = Math.floor((today - messageDate) / (1000 * 60 * 60 * 24));
        if (diffDays === 0) return 'TODAY';
        if (diffDays === 1) return 'YESTERDAY';
        const month = msgDate.toLocaleString('en-IN', { month: 'long' });
        return `${msgDate.getDate()} ${month.toUpperCase()} ${msgDate.getFullYear()}`;
    }

    formatTime(date) {
        try {
            return date.toLocaleTimeString('en-IN', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit', hour12: true });
        } catch { return ''; }
    }

    // ============================================
    // TAB HANDLERS
    // ============================================

    handleSmsTab() { this.switchTab('sms', 'SMS'); }
    handleWhatsAppTab() { this.switchTab('whatsapp', 'WhatsApp'); }

    switchTab(tab, type) {
        this.activeTab = tab;
        this.messageType = type;
        this.userScrolled = false;
        this.updatePhoneOptionsWithLastMessage();
        this.updateCachedCurrentMessages();
        setTimeout(() => { this.markVisibleMessagesAsRead(); this.scrollToBottom(); }, this.SCROLL_DELAY);
    }

    // ============================================
    // DELETE
    // ============================================

    async handleDeleteClick(event) {
        event.stopPropagation();
        const messageId = event.currentTarget.dataset.messageId;
        const messageDirection = event.currentTarget.dataset.direction;
        if (!messageId) { this.showToast('Error', 'Message ID not found', 'error'); return; }
        if (messageDirection === 'Received' && !this.canDeleteReceived) { this.showToast('Error', 'You do not have permission to delete received messages', 'error'); return; }
        if (messageDirection === 'Sent' && !this.canDeleteSent) { this.showToast('Error', 'You do not have permission to delete sent messages', 'error'); return; }
        const confirmed = await LightningConfirm.open({ message: 'Are you sure you want to delete this message?', variant: 'header', label: 'Delete Message', theme: 'warning' });
        if (confirmed) { this.deleteMessageById(messageId); }
    }

    deleteMessageById(messageId) {
        deleteMessage({ messageId })
            .then(() => {
                this.showToast('Success', 'Message deleted successfully', 'success');
                setTimeout(() => this.loadPhonesAndMessages(), this.RELOAD_DELAY);
            })
            .catch(err => this.handleError('Delete error:', err, 'Failed to delete message'));
    }

    // ============================================
    // PHONE SELECT
    // ============================================

    handlePhoneSelect(event) {
        const phone = event.currentTarget.getAttribute('data-phone');
        const phoneOption = this.phoneOptions.find(p => p.value === phone);
        this.selectedPhone = phone;
        this.selectedPhoneLabel = phoneOption?.label || phone;
        this.manualMessage = '';
        this.selectedTemplateId = '';
        this.templatePreview = '';
        this.hasPreview = false;
        this.phoneOptions = this.phoneOptions.map(p => ({ ...p, isActive: p.value === phone }));
        this.userScrolled = false;
        this.lastMessageCount = 0;
        this.updateCachedCurrentMessages();
        setTimeout(() => { this.markVisibleMessagesAsRead(); this.scrollToBottom(); }, this.SCROLL_DELAY);
    }

    handleManualMessage(event) { this.manualMessage = event.detail.value; }

    // ============================================
    // SEND
    // ============================================

    handleSend() {
        if (!this.validateSendInput()) return;

        this.isLoadingTemplate = true;

        sendMessage({
            recordId: this.recordId,
            phone: this.selectedPhone,
            message: this.manualMessage.trim(),
            type: this.messageType
        })
        .then(msgId => {
            this.pollStatus(msgId);
        })
        .catch(err => {
            this.isLoadingTemplate = false;
            this.showToast('Error', 'Failed to initiate: ' + err.body.message, 'error');
        });
    }

    pollStatus(msgId) {
        let attempts = 0;
        const interval = setInterval(() => {
            attempts++;

            getMessageStatus({ msgId: msgId })
            .then(result => {
                const parts = result.split('::');
                const status = parts[0];
                const reason = parts[1] || '';

                if (status === 'Sent') {
                    this.showToast('Success', 'Message Sent Successfully!', 'success');
                    this.stopProcess(interval);
                } else if (status === 'Failed') {
                    this.showToast('Delivery Failed', 'Error: ' + (reason || 'Check Credentials'), 'error');
                    this.stopProcess(interval);
                }

                if (attempts >= 7) {
                    this.showToast('Info', 'Message processing in background. Check chat bubbles.', 'info');
                    this.stopProcess(interval);
                }
            })
            .catch(err => {
                console.error('Polling error:', err);
                this.stopProcess(interval);
            });
        }, 1000);
    }

    stopProcess(interval) {
        if (interval) clearInterval(interval);
        this.isLoadingTemplate = false;
        this.manualMessage = '';
        this.loadPhonesAndMessages();
    }

    // ✅ CHANGED: validateSendInput — international phone length check
    validateSendInput() {
        if (!this.selectedPhone) {
            this.showToast('Error', 'Select a phone number', 'error');
            return false;
        }
        if (!this.manualMessage?.trim()) {
            this.showToast('Error', 'Type a message', 'error');
            return false;
        }
        const digitsOnly = this.selectedPhone.startsWith('+')
            ? this.selectedPhone.substring(1)
            : this.selectedPhone;
        if (digitsOnly.length < this.MIN_PHONE_LENGTH) {
            this.showToast('Error', 'Invalid phone number', 'error');
            return false;
        }
        return true;
    }

    // ============================================
    // SCROLL
    // ============================================

    scrollToBottom() {
        const container = this.template.querySelector('.message-list-container');
        if (container) container.scrollTop = container.scrollHeight;
    }

    attachScrollListener() {
        const container = this.template.querySelector('.message-list-container');
        if (container) container.addEventListener('scroll', this.handleScroll.bind(this));
    }

    removeScrollListener() {
        const container = this.template.querySelector('.message-list-container');
        if (container) container.removeEventListener('scroll', this.handleScroll.bind(this));
    }

    handleScroll(event) {
        const container = event.target;
        const isAtBottom = Math.abs(container.scrollHeight - container.scrollTop - container.clientHeight) < 5;
        this.userScrolled = !isAtBottom;
    }

    // ============================================
    // HELPERS
    // ============================================

    handleError(logMessage, error, userMessage) {
        console.error(logMessage, error);
        const errorMsg = error.body?.message || error.message || 'Unknown error';
        this.showToast('Error', `${userMessage}: ${errorMsg}`, 'error');
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: 'dismissable' }));
    }

    // ============================================
    // GETTERS
    // ============================================

    get currentChatMessages() { return this.cachedCurrentMessages; }
    get hasMessages() { return this.currentChatMessages?.length > 0; }
    get isSmsActive() { return this.activeTab === 'sms'; }
    get isWhatsAppActive() { return this.activeTab === 'whatsapp'; }
    get displaySmsUnreadCount() { return this.smsUnreadCount > 0 ? this.smsUnreadCount : null; }
    get displayWhatsAppUnreadCount() { return this.whatsappUnreadCount > 0 ? this.whatsappUnreadCount : null; }
    get cardTitle() { return this.objectLabel ? `${this.objectLabel} Chat` : 'Chat'; }
    get hasTemplates() { return this.templateOptions && this.templateOptions.length > 1; }
    get showSendArea() { return this.canSend; }
    get showLeftPanel() { return this.canView || this.canSend; }
}