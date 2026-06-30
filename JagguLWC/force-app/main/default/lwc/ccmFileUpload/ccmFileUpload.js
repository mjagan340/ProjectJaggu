import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import { getRecord } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import getRelatedFiles from '@salesforce/apex/CcmFileController.getRelatedFiles';
import deleteFile from '@salesforce/apex/CcmFileController.deleteFile';

const MAX_FILE_SIZE_DEFAULT = 10;
const ACCEPTED_FORMATS_DEFAULT = '.jpg,.jpeg,.png,.pdf';

export default class CcmFileUpload extends NavigationMixin(LightningElement) {
    @api recordId;
    @api cardTitle = 'CCM Files';
    @api acceptedFormats = ACCEPTED_FORMATS_DEFAULT;
    @api maxFileSizeMB = MAX_FILE_SIZE_DEFAULT;

    @track uploadedFiles = [];
    @track isLoading = false;
    @track isDragOver = false;
    @track errorMessage = '';
    @track wiredFilesResult;

    @wire(getRelatedFiles, { recordId: '$recordId' })
    wiredFiles(result) {
        this.wiredFilesResult = result;
        if (result.data) {
            this.uploadedFiles = result.data.map(f => ({
                ...f,
                iconName: this.getIconName(f.FileExtension),
                formattedSize: this.formatFileSize(f.ContentSize)
            }));
        } else if (result.error) {
            this.showToast('Error', 'Failed to load files.', 'error');
        }
    }

    get hasFiles() {
        return this.uploadedFiles && this.uploadedFiles.length > 0;
    }

    get dropZoneClass() {
        return `drop-zone slds-align_absolute-center slds-p-around_large ${this.isDragOver ? 'drag-over' : ''}`;
    }

    handleDragEnter(event) {
        event.preventDefault();
        this.isDragOver = true;
    }

    handleDragOver(event) {
        event.preventDefault();
        this.isDragOver = true;
    }

    handleDragLeave() {
        this.isDragOver = false;
    }

    handleDrop(event) {
        event.preventDefault();
        this.isDragOver = false;
        const files = event.dataTransfer.files;
        if (files.length > 0) {
            this.processFiles(files);
        }
    }

    handleZoneClick() {
        this.template.querySelector('[data-id="fileInput"]').click();
    }

    handleFileSelect(event) {
        const files = event.target.files;
        if (files.length > 0) {
            this.processFiles(files);
        }
    }

    processFiles(files) {
        this.errorMessage = '';
        const acceptedExtensions = this.acceptedFormats.split(',').map(e => e.trim().toLowerCase());
        const maxBytes = this.maxFileSizeMB * 1024 * 1024;

        Array.from(files).forEach(file => {
            const ext = '.' + file.name.split('.').pop().toLowerCase();
            if (!acceptedExtensions.includes(ext)) {
                this.errorMessage = `File type ${ext} is not supported. Accepted: ${this.acceptedFormats}`;
                return;
            }
            if (file.size > maxBytes) {
                this.errorMessage = `File ${file.name} exceeds the maximum size of ${this.maxFileSizeMB}MB.`;
                return;
            }
            this.uploadFile(file);
        });
    }

    uploadFile(file) {
        this.isLoading = true;
        const reader = new FileReader();
        reader.onload = () => {
            const base64 = reader.result.split(',')[1];
            import('@salesforce/apex/CcmFileController.uploadFile')
                .then(({ default: uploadFileApex }) => {
                    return uploadFileApex({
                        recordId: this.recordId,
                        fileName: file.name,
                        base64Data: base64,
                        contentType: file.type
                    });
                })
                .then(() => {
                    this.isLoading = false;
                    this.showToast('Success', `${file.name} uploaded successfully.`, 'success');
                    return refreshApex(this.wiredFilesResult);
                })
                .catch(error => {
                    this.isLoading = false;
                    this.errorMessage = `Upload failed: ${error.body?.message || 'Unknown error'}`;
                });
        };
        reader.readAsDataURL(file);
    }

    handlePreview(event) {
        const fileId = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: fileId }
        });
    }

    handleDelete(event) {
        const fileId = event.currentTarget.dataset.id;
        if (!confirm('Are you sure you want to delete this file?')) return;
        this.isLoading = true;
        deleteFile({ contentDocumentId: fileId })
            .then(() => {
                this.showToast('Success', 'File deleted successfully.', 'success');
                return refreshApex(this.wiredFilesResult);
            })
            .catch(error => {
                this.errorMessage = `Delete failed: ${error.body?.message || 'Unknown error'}`;
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    getIconName(extension) {
        const iconMap = {
            jpg: 'doctype:image', jpeg: 'doctype:image', png: 'doctype:image',
            pdf: 'doctype:pdf', doc: 'doctype:word', docx: 'doctype:word',
            xls: 'doctype:excel', xlsx: 'doctype:excel'
        };
        return iconMap[(extension || '').toLowerCase()] || 'doctype:unknown';
    }

    formatFileSize(bytes) {
        if (!bytes) return '';
        if (bytes < 1024) return `${bytes} B`;
        if (bytes < 1048576) return `${(bytes / 1024).toFixed(1)} KB`;
        return `${(bytes / 1048576).toFixed(1)} MB`;
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
