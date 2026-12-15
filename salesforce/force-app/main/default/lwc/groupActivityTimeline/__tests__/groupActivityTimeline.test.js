import { createElement } from 'lwc';
import GroupActivityTimeline from 'c/groupActivityTimeline';
import getTimeline from '@salesforce/apex/GroupActivityController.getTimeline';

jest.mock(
    '@salesforce/apex/GroupActivityController.getTimeline',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);

const person = (name, team) => ({ name, team });
const row = (key, over) => ({
    key, recordId: key, activityDate: '2026-10-01', subject: key, type: 'Email',
    accountId: 'a', accountName: 'Venue A', contactName: null, isUpcoming: false, copies: 1,
    people: [person('Ana', 'Account Management')], ...over
});
const DATA = {
    holdingId: 'h', holdingName: 'Top Group', isTruncated: false,
    rows: [
        row('future', { isUpcoming: true, activityDate: '2026-12-30', people: [person('Zed', 'SDR')] }),
        row('meeting', { type: 'Meeting', activityDate: '2026-10-06', copies: 3,
            people: [person('Ana', 'Account Management'), person('Ben', 'Onboarding & Activation')] }),
        row('email', {}),
        row('auto', { type: 'Task', people: [person('Integration User', 'Integration User')] })
    ]
};
const flush = () => Promise.resolve();

async function render(data) {
    const el = createElement('c-group-activity-timeline', { is: GroupActivityTimeline });
    el.recordId = '001000000000001AAA';
    document.body.appendChild(el);
    if (data) getTimeline.emit(data);
    await flush();
    return el;
}
const rows = (el) => el.shadowRoot.querySelectorAll('.row');
async function choose(el, name, value) {
    const box = [...el.shadowRoot.querySelectorAll('lightning-combobox')].find((b) => b.name === name);
    box.dispatchEvent(new CustomEvent('change', { detail: { value } }));
    await flush();
}

describe('c-group-activity-timeline', () => {
    afterEach(() => { while (document.body.firstChild) document.body.removeChild(document.body.firstChild); });

    it('shows one row per activity with every attendee', async () => {
        const el = await render(DATA);
        expect(rows(el)).toHaveLength(4);
        expect(el.shadowRoot.querySelectorAll('.details')[1].textContent)
            .toBe('Ana (Account Management), Ben (Onboarding & Activation) · Venue A');
    });
    it('lists people by latest past activity, without automation or upcoming items', async () => {
        const el = await render(DATA);
        const names = [...el.shadowRoot.querySelectorAll('.person strong')].map((n) => n.textContent);
        expect(names).toEqual(['Ana', 'Ben']);
    });
    it('filters by team and type', async () => {
        const el = await render(DATA);
        await choose(el, 'team', 'Account Management');
        expect(rows(el)).toHaveLength(2);
        await choose(el, 'type', 'Meeting');
        expect(rows(el)).toHaveLength(1);
        await choose(el, 'type', 'Call');
        expect(el.shadowRoot.querySelector('.empty').textContent).toBe('No activity matches these filters.');
    });
    it('explains when the account has no group', async () => {
        const el = await render({ isTruncated: false, rows: [] });
        expect(el.shadowRoot.querySelector('.empty').textContent).toBe('This account is not part of a group.');
    });
    it('passes the chosen period to Apex', async () => {
        const el = await render(DATA);
        await choose(el, 'days', '30');
        expect(getTimeline.getLastConfig()).toEqual({ accountId: '001000000000001AAA', days: 30 });
    });
    it('shows an error instead of an endless spinner', async () => {
        const el = await render();
        getTimeline.error({ message: 'No access' });
        await flush();
        expect(el.shadowRoot.querySelector('[role="alert"]').textContent).toContain('No access');
        expect(el.shadowRoot.querySelector('lightning-spinner')).toBeNull();
    });
});
