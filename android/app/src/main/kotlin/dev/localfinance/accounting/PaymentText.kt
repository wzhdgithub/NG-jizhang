package dev.localfinance.accounting

import java.security.MessageDigest
import java.text.Normalizer

internal fun sha256Hex(bytes: ByteArray): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }

internal data class PaymentCandidate(
    val source: String, val kind: String, val minor: Long, val fingerprint: String
)

internal object PaymentText {
    const val WECHAT = "com.tencent.mm"
    const val ALIPAY = "com.eg.android.AlipayGphone"
    private val wechatTitles = setOf("微信支付", "微信收款助手", "微信支付商家助手", "微信支付收款助手")
    private val alipayTitles = setOf("支付宝", "支付宝收款", "支付宝交易提醒", "收钱码", "账单通知")
    private val excluded = Regex("退款|返现|转账|红包|还款|提现|充值|待支付|支付失败|支付未成功|收款失败|扣款失败|未支付|已取消|已关闭")
    private val spending = Regex("付款成功|支付成功|支付凭证|支付金额|付款金额|消费金额|扣款成功|支出(?:了|金额|人民币|\\s*[¥0-9])")
    private val receipt = Regex("收款成功|收款到账|收款金额|收款通知|到账金额|到账人民币|收到付款|到账\\s*[¥0-9]|收款\\s*[¥0-9]")
    private val amount = Regex("(?:¥\\s*([-−]?[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)(?![0-9.]|,[0-9])|(?<![0-9.,])([-−]?[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)\\s*元)")
    private val order = Regex("(?:交易单号|交易订单号|订单号)\\s*:?\\s*([A-Za-z0-9-]{10,64})(?![A-Za-z0-9-])")

    fun parse(pkg: String, title: String, text: String, key: String, time: Long): PaymentCandidate? {
        val heading = normalize(title).trim()
        val source = when (pkg) {
            WECHAT -> if (heading in wechatTitles) "wechat" else return null
            ALIPAY -> if (heading in alipayTitles || heading.matches(Regex("付款成功|支付成功|收款成功|收款到账|交易提醒"))) "alipay" else return null
            else -> return null
        }
        val content = normalize(text)
        if (content.isBlank() || content.length > 640 || excluded.containsMatchIn("$heading $content")) return null
        val combined = "$heading $content"
        val income = receipt.containsMatchIn(combined)
        val expense = spending.containsMatchIn(combined)
        if (income == expense) return null
        val amounts = amount.findAll(combined).map { hit ->
            val preceding = combined.substring(0, hit.range.first).trimEnd().lastOrNull()
            if (preceding == '-' || preceding == '−') null
            else minor(hit.groupValues[1].ifEmpty { hit.groupValues[2] })
        }.distinct().take(2).toList()
        val cents = amounts.singleOrNull() ?: return null
        val identity = order.find(content)?.groupValues?.get(1)?.let { "order:$it" } ?: "notice:$key:$time"
        val kind = if (income) "income" else "expense"
        return PaymentCandidate(source, kind, cents, sha256Hex("$pkg:$identity:$kind:$cents".toByteArray(Charsets.UTF_8)))
    }

    private fun normalize(value: String): String = Normalizer.normalize(value, Normalizer.Form.NFKC)
        .replace("\u00a0", " ").replace(Regex("[\\r\\n\\t]+"), " ")

    private fun minor(value: String): Long? {
        val parts = value.replace(",", "").split('.', limit = 2)
        val units = parts.first().toLongOrNull()?.takeIf { it in 0..9999999999 } ?: return null
        val fraction = parts.getOrNull(1)?.padEnd(2, '0')?.toLongOrNull() ?: 0L
        return (units * 100 + fraction).takeIf { it > 0 }
    }
}
