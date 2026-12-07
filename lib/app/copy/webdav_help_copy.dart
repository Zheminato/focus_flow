/// WebDAV 配置帮助的文案。
///
/// 单独放成一个值对象，而不是往 [AppCopy] 里塞十几条 getter：
/// 教程是成段的长文，只有放在一起才看得出「先讲什么、再讲什么」。
/// 步骤本身必须是准确的——语气可以随风格变，操作路径不行。
class WebDavHelpCopy {
  const WebDavHelpCopy({
    required this.dialogTitle,
    required this.closeLabel,
    required this.heading,
    required this.intro,
    required this.steps,
    required this.notesTitle,
    required this.notes,
    required this.footer,
    required this.entryLabel,
  });

  /// 弹窗顶部左边那两个字
  final String dialogTitle;

  /// 弹窗顶部右边：关闭
  final String closeLabel;

  final String heading;
  final String intro;
  final List<String> steps;
  final String notesTitle;
  final List<String> notes;
  final String footer;

  /// 页面上的入口文案（连接配置卡片右上角）
  final String entryLabel;
}

/// 简约理性风格：直接给步骤，不寒暄。
const WebDavHelpCopy kWebDavHelpMinimal = WebDavHelpCopy(
  dialogTitle: '帮助',
  closeLabel: '关闭',
  heading: 'WebDAV 备份教程',
  intro: 'FocusFlow 把数据放在你自己的网盘里，坚果云、Nextcloud、群晖都可以。'
      '下面以坚果云为例：免费额度够用，也不用自己搭服务器。',
  steps: <String>[
    '打开 jianguoyun.com 注册并登录，点右上角的头像。',
    '进入「账户信息」，切到「安全选项」。',
    '在「第三方应用管理」里添加一个应用，名字填 FocusFlow 就行。',
    '生成的那串密码是「应用密码」，填它——不要填你的登录密码。',
    '服务器地址填 https://dav.jianguoyun.com/dav/，结尾的斜杠别丢。',
    '回到这个页面，把地址、账号、应用密码填好，点「保存配置」。',
    '点「测试连接」，通过之后再点「立即备份」。',
    '换设备时，在新设备上连同一个账号，从「远端备份」里挑一份恢复。',
  ],
  notesTitle: '自动备份说明',
  notes: <String>[
    '打开「自动同步」后，改完东西几秒内会自动同步一次，不用手动点。',
    '「立即备份」生成的是一份完整备份文件，换设备之前建议点一次。',
    '每台设备各占一个目录、各留各的快照，两台设备不会互相覆盖。',
    '备份文件里不含 WebDAV 密码，换设备需要重新填一次。',
  ],
  footer: '密码只保存在本机的系统密钥库里：不进备份文件，也不会出现在日志里。',
  entryLabel: '配置教程',
);

/// 摆烂文学风格：同一套步骤，语气松一点。
const WebDavHelpCopy kWebDavHelpLazy = WebDavHelpCopy(
  dialogTitle: '帮助',
  closeLabel: '知道了',
  heading: 'WebDAV 咋整',
  intro: '数据搁别人服务器上总有点不踏实，那就放自己网盘里。'
      '坚果云免费额度够用，照着点几下就完事。',
  steps: <String>[
    '先上 jianguoyun.com 注册登录，点右上角头像。',
    '进「账户信息」，切到「安全选项」。',
    '「第三方应用管理」里加个应用，名字随便，写 FocusFlow 也行。',
    '它给的那串密码是「应用密码」，填这个，别填登录密码。',
    '服务器地址：https://dav.jianguoyun.com/dav/，末尾的斜杠别手滑删了。',
    '回来把地址、账号、应用密码填上，点「保存配置」。',
    '点「测试连接」，绿了点「立即备份」。',
    '换手机就登同一个账号，在「远端备份」里挑一份恢复。',
  ],
  notesTitle: '自动备份那点事',
  notes: <String>[
    '「自动同步」开着的话，改完几秒自己就传了，不用你操心。',
    '「立即备份」是留一份完整存档，换设备前记得点一下。',
    '每台设备自己一个目录，你手机和平板不会互相盖掉。',
    '备份里没有你的 WebDAV 密码，换设备得再填一遍。',
  ],
  footer: '密码只搁在本机密钥库里：不进备份、不进日志。',
  entryLabel: '咋填？看教程',
);
