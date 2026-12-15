import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import getTimeline from '@salesforce/apex/GroupActivityController.getTimeline';

const ALL = 'all';
const AUTOMATION_TEAM = 'Integration User';
const ICONS = {
    Email: 'utility:email',
    Call: 'utility:call',
    Meeting: 'utility:event',
    Task: 'utility:task'
};

export default class GroupActivityTimeline extends NavigationMixin(LightningElement) {
    @api recordId;
    days = '90';
    team = ALL;
    type = ALL;
    timeline;
    error;
    wired;

    periodOptions = [
        { label: 'Last 30 days', value: '30' },
        { label: 'Last 90 days', value: '90' },
        { label: 'Last 180 days', value: '180' },
        { label: 'All time', value: '0' }
    ];
    typeOptions = [
        { label: 'All types', value: ALL },
        ...Object.keys(ICONS).map((value) => ({ label: value, value }))
    ];

    get daysNumber() {
        return Number(this.days);
    }

    @wire(getTimeline, { accountId: '$recordId', days: '$daysNumber' })
    onTimeline(result) {
        this.wired = result;
        this.timeline = result.data;
        this.error = result.error;
    }

    get isLoading() {
        return !this.timeline && !this.error;
    }
    get errorMessage() {
        if (!this.error) return undefined;
        return `The group timeline could not be loaded. ${this.error.body?.message ?? ''}`.trim();
    }
    get cardTitle() {
        const name = this.timeline?.holdingName;
        return name ? `Group activity: ${name}` : 'Group activity';
    }
    get isTruncated() {
        return this.timeline?.isTruncated;
    }
    get rows() {
        return this.timeline?.rows ?? [];
    }

    get teamOptions() {
        const teams = new Set(this.rows.flatMap((row) => row.people.map((p) => p.team).filter(Boolean)));
        // Keep the current choice in the list when a shorter period has no rows for it.
        if (this.team !== ALL) teams.add(this.team);
        return [{ label: 'All teams', value: ALL }, ...[...teams].sort().map((t) => ({ label: t, value: t }))];
    }

    get visibleRows() {
        return this.rows
            .filter((row) => this.team === ALL || row.people.some((p) => p.team === this.team))
            .filter((row) => this.type === ALL || row.type === this.type)
            .map((row) => {
                const people = row.people.map((p) => (p.team ? `${p.name} (${p.team})` : p.name)).join(', ');
                return {
                    ...row,
                    label: row.subject || '(no subject)',
                    icon: ICONS[row.type] ?? ICONS.Task,
                    details: [people, row.accountName, row.contactName && `with ${row.contactName}`]
                        .filter(Boolean)
                        .join(' · ')
                };
            });
    }
    get hasRows() {
        return this.visibleRows.length > 0;
    }
    get emptyMessage() {
        if (!this.timeline || this.hasRows) return undefined;
        if (!this.timeline.holdingId) return 'This account is not part of a group.';
        return 'No activity matches these filters.';
    }

    /** Latest past activity per person, most recent first. Automation and upcoming items do not count. */
    get peopleInTouch() {
        const latest = new Map();
        this.rows
            .filter((row) => !row.isUpcoming)
            .forEach((row) =>
                row.people
                    .filter((p) => p.team !== AUTOMATION_TEAM)
                    .forEach((p) => {
                        const key = `${p.name}|${p.team}`;
                        const seen = latest.get(key);
                        if (!seen || row.activityDate > seen.last) {
                            latest.set(key, { key, name: p.name, team: p.team ?? 'no team', last: row.activityDate });
                        }
                    })
            );
        return [...latest.values()].sort((a, b) => b.last.localeCompare(a.last));
    }
    get hasContacts() {
        return this.peopleInTouch.length > 0;
    }

    handleFilter(event) {
        this[event.target.name] = event.detail.value;
    }
    handleRefresh() {
        return refreshApex(this.wired);
    }
    handleOpen(event) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' }
        });
    }
}
