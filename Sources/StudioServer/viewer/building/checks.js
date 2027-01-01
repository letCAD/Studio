// What the checks found: requirements that aren't met, and parts that overlap or come too close. "Show checks" in the settings hides it
import { page } from '../page.js';
import { $ } from '../helpers.js';

$('show-checks').checked = localStorage.getItem('code2cad.checks') !== 'off';
export const showsChecks = () => $('show-checks').checked;

const needs = /^requirement /,
  fits = /^(overlap|gap) .*: |touch, keep /;
// what is wrong with a build; something else than a check always is
export const problems = report =>
  (report?.problems ?? []).filter(p => showsChecks() || (!needs.test(p) && !fits.test(p)));
// without those shown in a list of their own
export const unlisted = report => problems(report).filter(p => !needs.test(p) && (!report.clearance || !fits.test(p)));
export const requirements = () => page.requirements.filter(r => showsChecks() || !r.check);
