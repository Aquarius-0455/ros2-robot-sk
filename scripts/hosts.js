#!/usr/bin/env node
// hosts.js — 解析 ros2-robot 主机清单，供 ros2-ssh.sh 调用。
//
// 用法:
//   node hosts.js list    <hosts.json>
//   node hosts.js resolve <hosts.json> <alias>
//
// list    输出可读的主机表。
// resolve 输出可直接 eval 的 shell 变量赋值（值已做 shell 安全转义）。
//
// 清单格式: {"hosts":[{alias,host,port,user,keyPath,rosDistro,workspace,domainId,setupCommands}]}
// 也接受裸数组 [...]。不存明文密码。

'use strict';

const fs = require('fs');

function fail(msg, code = 1) {
  process.stderr.write(msg + '\n');
  process.exit(code);
}

function load(file) {
  let raw;
  try {
    raw = fs.readFileSync(file, 'utf8');
  } catch (e) {
    fail(`无法读取主机清单 ${file}: ${e.message}`, 2);
  }
  let j;
  try {
    j = JSON.parse(raw);
  } catch (e) {
    fail(`主机清单 ${file} 不是合法 JSON: ${e.message}`, 2);
  }
  const hosts = Array.isArray(j) ? j : j && Array.isArray(j.hosts) ? j.hosts : null;
  if (!hosts) {
    fail(`主机清单 ${file} 格式不对：应为 {"hosts":[...]} 或 [...]`, 2);
  }
  return hosts;
}

// 单引号包裹，并把内部单引号转义为 '\'' —— 结果可安全放进 bash 的 eval
const q = (s) => "'" + String(s).replace(/'/g, "'\\''") + "'";

function resolve(file, alias) {
  const hosts = load(file);
  const h = hosts.find((x) => x && x.alias === alias);
  if (!h) {
    const names = hosts.map((x) => x && x.alias).filter(Boolean);
    fail(
      `未找到主机别名 "${alias}"\n` +
        (names.length
          ? `可用别名: ${names.join(', ')}`
          : `清单 ${file} 里还没有任何主机，请先添加。`),
      3
    );
  }
  if (!h.host) fail(`别名 "${alias}" 缺少 host 字段`, 4);
  if (!h.user) fail(`别名 "${alias}" 缺少 user 字段`, 4);

  // 工作空间路径要写成远端 shell 能展开的形式：
  //   "ros2_ws" / "~/ros2_ws" -> "$HOME"/'ros2_ws'
  //   "/opt/ws"               -> '/opt/ws'
  // 注意：$HOME 必须留给远端展开，本地不能展开它 —— 所以整段再经 q() 单引号包裹，
  // eval 时原样赋值，远端 bash 执行时才会展开 $HOME。
  const ws = h.workspace || '';
  let wsRaw = '';
  if (ws) {
    const part = ws.startsWith('~/') ? ws.slice(2) : ws.startsWith('/') ? null : ws;
    if (part === null) wsRaw = q(ws); // 绝对路径
    else wsRaw = '"$HOME"/' + q(part);
  }
  const wsQ = wsRaw ? q(wsRaw) : '';

  const setup = Array.isArray(h.setupCommands) ? h.setupCommands : [];
  const out = [
    `H_HOST=${q(h.host)}`,
    `H_PORT=${q(h.port || 22)}`,
    `H_USER=${q(h.user)}`,
    `H_KEY_PATH=${q(h.keyPath || '')}`,
    `H_ROS_DISTRO=${q(h.rosDistro || '')}`,
    `H_WORKSPACE=${q(ws)}`,
    `H_WORKSPACE_Q=${wsQ}`,
    `H_DOMAIN_ID=${h.domainId === undefined || h.domainId === null ? "''" : q(h.domainId)}`,
    `H_SETUP_N=${setup.length}`,
  ];
  setup.forEach((c, i) => out.push(`H_SETUP_${i}=${q(c)}`));
  process.stdout.write(out.join('\n') + '\n');
}

function list(file) {
  const hosts = load(file);
  if (!hosts.length) {
    process.stdout.write(`主机清单 ${file} 里还没有任何主机。\n`);
    return;
  }
  const rows = hosts.map((h) => [
    h.alias || '(无别名)',
    `${h.user || '?'}@${h.host || '?'}:${h.port || 22}`,
    h.rosDistro || '(自动探测)',
    h.workspace || '-',
    h.domainId === undefined || h.domainId === null ? '-' : String(h.domainId),
  ]);
  const head = ['ALIAS', 'CONNECTION', 'ROS_DISTRO', 'WORKSPACE', 'DOMAIN_ID'];
  const widths = head.map((c, i) => Math.max(c.length, ...rows.map((r) => String(r[i]).length)));
  const fmt = (r) => r.map((c, i) => String(c).padEnd(widths[i])).join('  ');
  process.stdout.write(fmt(head) + '\n');
  process.stdout.write(widths.map((w) => '-'.repeat(w)).join('  ') + '\n');
  rows.forEach((r) => process.stdout.write(fmt(r) + '\n'));
}

const [cmd, file, alias] = process.argv.slice(2);
if (!cmd || !file) {
  fail('用法: hosts.js <list|resolve> <hosts.json> [alias]');
}
if (cmd === 'list') {
  list(file);
} else if (cmd === 'resolve') {
  if (!alias) fail('resolve 需要 alias 参数');
  resolve(file, alias);
} else {
  fail(`未知子命令: ${cmd}`);
}
