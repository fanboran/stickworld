import { ref } from "vue";

/* 跨面板的「手选待业者」：右栏名册点人 → 组织卡槽位弹层里放入/点空槽直接落位。
   只存 pid；人一旦入编（org 非空）或取消选择即清空，来源以 sim.idle() 为准。 */
export const pick = ref("");
