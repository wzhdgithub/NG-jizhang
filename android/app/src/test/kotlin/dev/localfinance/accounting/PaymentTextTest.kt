package dev.localfinance.accounting

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class PaymentTextTest {
    @Test fun recognizesCurrencyAndDirectionFromSupportedPaymentTitles() {
        val wx = PaymentText.parse(PaymentText.WECHAT, "微信支付",
            "支付凭证：支付金额 ￥１，２３４．５０", "fixture", 9000)!!
        assertEquals("wechat", wx.source)
        assertEquals("expense", wx.kind)
        assertEquals(123450L, wx.minor)
        val alipay = PaymentText.parse(PaymentText.ALIPAY, "收款成功",
            "收款到账 12.05 元", "fixture", 10000)!!
        assertEquals("income", alipay.kind)
        assertEquals(1205L, alipay.minor)
    }

    @Test fun ignoresUnknownSourcesConversationAmbiguityAndNonOrdinaryOperations() {
        assertNull(PaymentText.parse("dev.localfinance.fixture", "微信支付", "付款成功 ￥10.00", "fixture", 1))
        assertNull(PaymentText.parse(PaymentText.WECHAT, "朋友", "付款成功 ￥10.00", "fixture", 1))
        assertNull(PaymentText.parse(PaymentText.WECHAT, "微信支付", "退款成功 ￥10.00", "fixture", 1))
        assertNull(PaymentText.parse(PaymentText.WECHAT, "微信支付", "待支付：支付金额 ￥10.00", "fixture", 1))
        assertNull(PaymentText.parse(PaymentText.ALIPAY, "付款成功", "支付 ￥10.00，另有优惠 ￥3.00", "fixture", 1))
    }

    @Test fun sameEventIsStableAndSeparateEqualPaymentsRemainSeparate() {
        fun convert(key: String, timestamp: Long, order: String = "") = PaymentText.parse(
            PaymentText.ALIPAY, "付款成功", "支付金额 ￥8.00 $order", key, timestamp
        )?.fingerprint
        val first = convert("fixture-1", 1000)
        assertNotNull(first)
        assertEquals(first, convert("fixture-1", 1000))
        assertNotEquals(first, convert("fixture-2", 1000))
        assertEquals(
            convert("fixture-1", 1000, "交易单号 202612010001QA"),
            convert("fixture-2", 2000, "交易单号 202612010001QA")
        )
    }

    @Test fun rejectedAmountsCannotBecomePositiveOrBeTruncated() {
        for (amount in listOf("￥1,23", "￥1.234", "-￥12.00", "￥-12.00", "−12.00 元")) {
            assertNull(PaymentText.parse(PaymentText.ALIPAY, "付款成功", "支付金额 $amount", "fixture", 1))
        }
    }
}
