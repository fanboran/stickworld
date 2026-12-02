/* 城镇镜头——纯规则，无头跑：默认框住市政厅；跟着活动中心走；外部焦点先停几秒再漂回；
   玩家一拖或一缩放，镜头就归玩家；面板开着停住；缩放以指针下的那一点为锚；不出街界。 */

import { describe, expect, it } from 'vitest';
import { SCENE_TOP, TownCamera } from '@/app/scene/townCamera';

const W = 390;
const H = 844;
/** 一条从 −40 到 40 的街（含产地） */
const STREET = { x0: -40, x1: 40 };
const DT = 1 / 30;

const run = (cam: TownCamera, sec: number): void => {
  for (let i = 0; i < Math.round(sec * 30); i++) cam.tick(DT, STREET);
};
const near = (a: number, b: number, tol = 0.05): boolean => Math.abs(a - b) < tol;

describe('城镇镜头', () => {
  it('时钟倒退或巨帧不把镜头毒成 NaN', () => {
    const cam = new TownCamera(W, H);
    cam.tick(-106, STREET);
    expect(Number.isFinite(cam.px)).toBe(true);
    expect(Number.isFinite(cam.gy)).toBe(true);
    cam.tick(Number.NaN, STREET);
    expect(Number.isFinite(cam.px)).toBe(true);
    expect(Number.isFinite(cam.gy)).toBe(true);
  });

  it('默认：市政厅在屏幕正中，街面落在可用段里', () => {
    const cam = new TownCamera(W, H);
    cam.tick(DT, STREET);
    expect(cam.x(0)).toBe(W / 2);
    // 上留天与远山，下留草地：街面在常驻界面之间靠上一点
    expect(cam.gy).toBeGreaterThan(SCENE_TOP + 150);
    expect(cam.gy).toBeLessThan(H - 150);
    // 默认取景框住二十来个身位宽
    expect(cam.x(10) - cam.x(-10)).toBeGreaterThan(W * 0.75);
    expect(cam.x(10) - cam.x(-10)).toBeLessThan(W * 1.1);
  });

  it('跟着活动中心走；中心挪了，镜头慢慢巡过去', () => {
    const cam = new TownCamera(W, H);
    cam.activity(12);
    run(cam, 20);
    expect(near(cam.camX, 12)).toBe(true);
    cam.activity(-30);
    // 隔着四十二个身位：头两秒匀速滑十四个身位（七个身位一秒），是巡游不是甩镜
    run(cam, 2);
    expect(cam.camX).toBeCloseTo(-2, 3);
    // 离目标四五个身位时才换成缓入；整趟六七秒滑完
    run(cam, 6);
    expect(near(cam.camX, -30, 0.5)).toBe(true);
    run(cam, 40);
    expect(near(cam.camX, -30)).toBe(true);
  });

  it('外部指定焦点：一秒内到位，停几秒，再漂回活动中心', () => {
    const cam = new TownCamera(W, H);
    cam.activity(5);
    run(cam, 20);
    cam.set(-20, 1.5);
    run(cam, 1);
    expect(near(cam.camX, -20, 0.5)).toBe(true);
    expect(near(cam.zoom, 1.5, 0.05)).toBe(true);
    run(cam, 5);
    expect(near(cam.camX, -20, 0.5)).toBe(true);
    run(cam, 40);
    expect(near(cam.camX, 5, 0.5)).toBe(true);
  });

  it('玩家一拖，镜头就归玩家：活动中心再怎么挪都不动；外部指定焦点才交还', () => {
    const cam = new TownCamera(W, H);
    cam.activity(5);
    run(cam, 20);
    cam.pan(150, 0);
    run(cam, 30);
    const held = cam.camX;
    // 往右拖 150 像素：镜头往左让出大约九个身位
    expect(held).toBeLessThan(-3);
    expect(held).toBeGreaterThan(-5);
    cam.activity(-10);
    run(cam, 30);
    expect(near(cam.camX, held)).toBe(true);
    cam.set(8, Number.NaN);
    run(cam, 3);
    expect(near(cam.camX, 8, 0.5)).toBe(true);
  });

  it('面板开着时停住；关上之后缓两秒再跟', () => {
    const cam = new TownCamera(W, H);
    cam.activity(20);
    cam.setFollowing(false);
    run(cam, 20);
    expect(near(cam.camX, 0)).toBe(true);
    cam.setFollowing(true);
    run(cam, 1);
    expect(near(cam.camX, 0, 0.5)).toBe(true);
    run(cam, 40);
    expect(near(cam.camX, 20)).toBe(true);
  });

  it('缩放：以哪一点为中心放大，那一点底下的东西不动；缩完镜头归玩家', () => {
    const cam = new TownCamera(W, H);
    cam.tick(DT, STREET);
    const sx = 120;
    const sy = cam.gy + 20;
    const before = cam.screenToWorld(sx, sy);
    cam.zoomAt(1.8, sx, sy);
    run(cam, 3);
    const after = cam.screenOf(before.x, before.y);
    expect(Math.abs(after.x - sx)).toBeLessThan(1);
    expect(Math.abs(after.y - sy)).toBeLessThan(1);
    cam.activity(30);
    run(cam, 20);
    expect(Math.abs(cam.screenOf(before.x, before.y).x - sx)).toBeLessThan(1);
  });

  it('不出街界：街的两端最多各多留两个身位', () => {
    const cam = new TownCamera(W, H);
    cam.activity(100);
    run(cam, 30);
    expect(cam.screenOf(STREET.x1, 0).x).toBeLessThanOrEqual(W - 2 * cam.px + 0.5);
    cam.activity(-100);
    run(cam, 60);
    expect(cam.screenOf(STREET.x0, 0).x).toBeGreaterThanOrEqual(2 * cam.px - 0.5);
  });
});
