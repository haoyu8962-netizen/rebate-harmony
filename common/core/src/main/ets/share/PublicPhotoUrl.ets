/** 公开图片只接受有公共域名形式的 HTTPS 绝对地址。下载端还会禁止重定向、限制字节并检查解码。 */
export class PublicPhotoUrl {
  static allowed(value: string): boolean {
    if (value.length > 4096 || /[\s\\\u0000-\u001f\u007f]/.test(value)) {
      return false;
    }
    const match = /^https:\/\/([a-z0-9.-]+)(?::443)?(?:[/?][^\s\\]*)?$/i.exec(value);
    if (match === null || match[1].length > 253) {
      return false;
    }
    const labels = match[1].toLowerCase().split('.');
    if (labels.length < 2 || labels.some((part: string): boolean =>
      !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(part))) {
      return false;
    }
    const suffix = labels[labels.length - 1];
    // 过滤 local 开头的本地域名后缀（含开发机及本地网络默认搜索域），也不接收保留域与内网别名。
    return /^[a-z]{2,63}$/.test(suffix) && !suffix.startsWith('local') &&
      !['internal', 'lan', 'home', 'intranet', 'example', 'invalid', 'test', 'corp', 'arpa', 'onion'].includes(suffix);
  }
}
