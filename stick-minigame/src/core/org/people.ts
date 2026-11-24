/* 人员——生成、索引与增删。
   档案确定性：同 seed 下一个人的属性/技能只由他的 id 决定（deriveRng），
   与何时生成、离线补跑多少次无关。 */

import { SKILLS, SKILL_IDS, type SkillId } from '../catalog/skills';
import type { AttrKey, GameState, Person } from '../state/types';
import { ATTR_KEYS } from '../state/types';
import { bus } from '../state/events';
import { deriveRng, pick, type Rng } from '../util/rng';

const SURNAMES = [
  '赵', '钱', '孙', '李', '周', '吴', '郑', '王', '冯', '陈', '蒋', '沈', '韩', '杨', '秦', '许',
  '何', '吕', '施', '张', '孔', '曹', '严', '华', '金', '魏', '陶', '姜', '戚', '谢', '邹', '苏',
];
const GIVEN = [
  '大壮', '二牛', '铁柱', '石头', '阿禾', '小满', '春生', '秋收', '冬子', '有粮', '来福', '安生',
  '勤', '朴', '实', '诚', '慧', '敏', '巧', '壮', '坚', '灵', '山', '河', '林', '禾', '木', '水',
];

export function genName(r: Rng): string {
  return pick(r, SURNAMES) + pick(r, GIVEN);
}

/* 人员索引：id → 对象。WeakMap 挂在状态上——同一份状态只建一次；
   读档/深拷贝得到的是新对象，索引按新人表重建，不会串号。 */
const index = new WeakMap<GameState, Map<number, Person>>();

export function peopleIndex(s: GameState): Map<number, Person> {
  let m = index.get(s);
  if (!m) {
    m = new Map();
    for (const p of Object.values(s.people)) m.set(p.id, p);
    index.set(s, m);
  }
  return m;
}

/** 按人表重建索引（读档对齐目录后调用） */
export function reindexPeople(s: GameState): void {
  const m = new Map<number, Person>();
  for (const p of Object.values(s.people)) m.set(p.id, p);
  index.set(s, m);
}

export const personById = (s: GameState, id: number): Person | undefined => peopleIndex(s).get(id);

export function addPerson(s: GameState, p: Person): void {
  s.people[p.id] = p;
  peopleIndex(s).set(p.id, p);
  bus.emit('personArrived', { id: p.id });
}

export function removePerson(s: GameState, id: number, reason: 'left' | 'died'): void {
  const p = s.people[id];
  if (!p) return;
  if (p.org !== 0) {
    const slot = s.orgs[p.org]?.slots[p.slot];
    if (slot) slot.persons = slot.persons.filter(x => x !== id);
  }
  s.army.mobilized = s.army.mobilized.filter(x => x !== id);
  // 经办中的筹建单随人作废
  s.orgTasks = s.orgTasks.filter(t => t.pid !== id);
  delete s.people[id];
  peopleIndex(s).delete(id);
  bus.emit('personLeft', { id, reason });
}

export interface PersonFixed {
  attr?: Record<AttrKey, number>;
  skills?: SkillId[];
  founder?: boolean;
}

/** 新建一人。fixed 缺省时属性按班底/移民两档掷点，技能按移民携带率掷点 */
export function newPerson(s: GameState, name: string, fixed: PersonFixed = {}, migrant = false): Person {
  const id = s.seq.person++;
  const rng: Rng = deriveRng(s.seed, id, migrant ? 2 : 1);
  const isFounder = fixed.founder === true;
  const lo = isFounder ? 2 : 3;
  const hi = isFounder ? 8 : 9;
  const attr = { ...fixed.attr } as Record<AttrKey, number>;
  for (const k of ATTR_KEYS) {
    if (attr[k] === undefined) attr[k] = lo + Math.floor(rng() * (hi - lo + 1));
  }
  let skills: SkillId[];
  if (fixed.skills) {
    skills = [...fixed.skills];
  } else {
    skills = [];
    for (const id2 of SKILL_IDS) if (rng() < SKILLS[id2].migRate) skills.push(id2);
  }
  const p: Person = {
    id,
    name: name || genName(rng),
    org: 0,
    slot: '',
    attr,
    skills,
    gear: { weapon: null, shield: false, armor: null, helm: false, ammo: 0 },
    injured: 0,
    idleT: 0,
  };
  if (isFounder) p.founder = true;
  addPerson(s, p);
  return p;
}

/** 外来匠人：技能携带率高于本地出生（稀缺手艺随移民进场） */
export const addImmigrant = (s: GameState, name = ''): Person => newPerson(s, name, {}, true);

/** 待业者 id（按 id 升序——保证确定性） */
export function idlePeople(s: GameState): number[] {
  const out: number[] = [];
  for (const p of Object.values(s.people)) {
    if (p.org === 0 && p.injured <= 0) out.push(p.id);
  }
  return out;
}
