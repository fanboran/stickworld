/* 核心层总出口——表现层与测试只从这里进。
   分层：catalog（纯数据）→ state（状态与存档）→ org（编制）→ sim（模拟）→ api（指令）。 */

export * from './catalog';
export * from './state/types';
export { newGame, START_POP, startStock } from './state/newGame';
export { serialize, deserialize, sanityCheck, alignToCatalog, MIGRATIONS, SAVE_VERSION, FEED_IN_SAVE } from './state/save';
export { feed, FEED_MAX } from './state/feed';
export { bus, type CoreEvents } from './state/events';

export * as queries from './org/queries';
export {
  housingCap, mineCap, satWarehouses, warehouseCount, itemCat, canPay, pay, gain, lacking, resOf,
  catCap, catRoom, catTotal, capTotal, resTotal, pileTotal,
  liveOrgs, orgsOfTpl, firstOrgOf, allMembers, membersOf, activeMembers, subtreeOrgs, leadSlotId, orgSlotDef, onDuty, orgActive,
  orgEquip, slotOrder, attrAvg, attrMult,
} from './org/base';
export {
  stallInfo, RESTING, RULE_STOP, HELD, QUIET, interiorCap, interiorUsed, interiorLayout, cityCells, stockTargetOf, stepAtTarget, hasInputs,
  reservedOf, heldForConstruction,
  stepReady, stepCanRun, wipOf, WIP_CAP, tabUnlocked, hasDesigner, hasArmy, collectCrews,
  intelInterval, staffingByTpl, militaryStaffed, ALL_PILES, stallFix, producerOf, rawOrgOf,
} from './org/queries';
export type { TabId, Crews, InteriorCell, StallFix } from './org/queries';
export { orgOutputs, orgRollup } from './org/rollup';
export type { OrgRollup } from './org/rollup';
export {
  ORG_RULE_SLOTS, RULE_BOOST, COND_LEVELS, QUOTA_LEVELS,
  rulesOf, ruleActive, condHolds, ruleFx, ruleStopped, ruleQuota, condText, actText, ruleText,
  condOptions, ruleSteps, ruleValid, stepDefOf,
} from './org/rules';
export type { RuleFx } from './org/rules';
export { WIRE_KEEPS, WIRE_DEFAULT_KEEP, wiresOf, inputItemsOf, eatsItem, suppliersOf, wireValid, freeOf } from './org/wires';
export { CHECKIN_REWARDS, CHECKIN_CYCLE, checkinView, claimCheckin } from './sim/checkin';
export type { CheckinView } from './sim/checkin';
export {
  interiorCols, FLOOR_TRAVEL, TRAVEL_MAX, TRAVEL_MIN, LAYOUT_REWORK_H, LAYOUT_REWORK_MULT,
  layoutOf, defaultLayoutOf, travelOf, layoutFactor, orgInteriorFactor, moveBlocked, moveDevice,
} from './interior/layout';
export type { Layout, Slot as InteriorSlot } from './interior/layout';
export { OUT_CAP, outTotal, outItem, outRoom, outTake, outOfOrg, outTotalOfOrg, outFullOfOrg } from './org/outbox';
export {
  streetOf, streetUsed, streetReserved, streetCap, streetRoom, pickBuildSide,
  spanCenter, nearestWarehouseCells, haulFactor, siteHaulFactor,
  extendCost, extendBlocked, pickExtendSide, STREET_BASE, STREET_EXTEND, STREET_MAX_LV,
} from './street';
export type { Street, StreetSpan, Wing } from './street';
export { orgThroughput } from './org/throughput';
export { productionOverview } from './org/throughputOverview';
export type {
  BindKind, FlowLine, StepFlow, OrgBinding, OrgThroughput,
} from './org/throughput';
export type { OverviewBottleneck, ProductionOverview } from './org/throughputOverview';
export { upgradePlan, upgradeOrg } from './org/groups';
export type { UpgradePlan } from './org/groups';
export { SHIFT_MAX, shiftCost, expandBlocked, expandOrg } from './org/expand';
export { AUTO_EVERY, AUTO_MIN_MEMBERS, autoBlocked, runAutonomy } from './sim/autonomy';
export { personById, idlePeople, newPerson, addImmigrant, removePerson, reindexPeople } from './org/people';
export {
  addOrgRaw, addOrgSlot, createOrgAt, createBlocked, startOrgTask, delOrg, seatHomelessOrg, putPerson, putBest,
  removeMember, slotCap, slotRoom, reqMet, cancelOrgTask,
} from './org/ops';
export { isMilitaryOrg, staffOnce } from './sim/hr';
export { intakeOn } from './sim/notify';
export { tick, advance, TICK_H } from './sim/tick';
export { armyOf, squadsOf, squadSlotIds, armyRoom, armyView, muster, equipArmy, releaseArmy, SITES, waveSite } from './sim/army';
export type { ArmyView, SquadView, SoldierView, SiteView } from './sim/army';
export { runTrial, planTrial, settleTrial } from './sim/expedition';
export type { TrialOutcome, TrialPlan, TrialPlanResult } from './sim/expedition';
export type { SiteDef } from './sim/sites';
export { BOARD, TAKEN_MAX, marketView, runMarket, takeOffer, dropOffer, deliverOffer } from './sim/market';
export type { MarketView, MarketRow } from './sim/market';
export { PENDING_MAX, PETITION_GAP, PETITION_LIFE, FIRST_AT, PETITIONS, runCourt, decidePetition, courtView } from './sim/court';
export type { CourtView, CourtCard, CourtChoiceView } from './sim/court';
export { DAILY_NAMES, runDaily, dailyView } from './sim/daily';
export type { DailyView, DailyGoalView } from './sim/daily';
export {
  PLAYER, WORLD_DAY, FACTIONS, ensureWorld, cityById, ownedCities, cityDefenders, worldDay, runWorld, worldView, assaultCity, planAssault, settleAssault,
} from './sim/world';
export type { CityView, WorldView, AssaultPlan, AssaultPlanResult } from './sim/world';
export { buildBlocked, planShell, planFloor, planInterior, planTotal, BUILDABLE } from './sim/plan';
export { lendHand, handStatus, activePhases, HELP_SHARE, HELP_CAP } from './sim/construct';
export type { HandStatus, HandOut } from './sim/construct';
export { orderEta, etaText, aboutHours } from './sim/eta';
export type { Eta } from './sim/eta';
export { decodeGoal, encodeGoal } from './sim/learning';
export { dispatch } from './api/dispatch';
export { RECOMMENDED_JOBS, type Job } from './guide/jobs';
export { Staffer } from './guide/staffing';
export { advise, tips, applyAct, advisorSpare, chainOf, orgLink, pickSide } from './guide/advisor';
export { stallFocus } from './guide/stall';
export { orgExceptions, EXCEPTION_MAX } from './guide/exceptions';
export type { OrgException, ExceptionChoice } from './guide/exceptions';
export type { Act, Focus, Step, Tip } from './guide/advisor';
export { MILESTONES, GUIDE_LAST, checkMilestones, milestoneList } from './guide/milestones';
export type { StampInfo } from './guide/milestones';
export type { Milestone } from './guide/milestones';
export type { Command, Result, Side } from './api/types';
export { ok, fail } from './util/result';
