package com.hrm.kpi_dss;

import com.hrm.kpi_dss.repository.ChiTietDanhGiaRepository;
import com.hrm.kpi_dss.repository.DuBaoNghiViecAiRepository;
import com.hrm.kpi_dss.repository.KhungNangLucRepository;
import com.hrm.kpi_dss.repository.NhanVienRepository;
import com.hrm.kpi_dss.repository.PhieuDanhGiaRepository;
import com.hrm.kpi_dss.repository.PhongBanRepository;
import com.hrm.kpi_dss.service.AiService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;

import java.util.Collections;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class AiServiceChatTest {

    private AiService aiService;

    @BeforeEach
    void setUp() {
        DuBaoNghiViecAiRepository duBaoRepo = Mockito.mock(DuBaoNghiViecAiRepository.class);
        NhanVienRepository nvRepo = Mockito.mock(NhanVienRepository.class);
        PhieuDanhGiaRepository phieuRepo = Mockito.mock(PhieuDanhGiaRepository.class);
        ChiTietDanhGiaRepository ctRepo = Mockito.mock(ChiTietDanhGiaRepository.class);
        KhungNangLucRepository knlRepo = Mockito.mock(KhungNangLucRepository.class);
        PhongBanRepository pbRepo = Mockito.mock(PhongBanRepository.class);

        Mockito.when(duBaoRepo.findAllByOrderByTyLeRuiRoDesc()).thenReturn(Collections.emptyList());
        Mockito.when(nvRepo.count()).thenReturn(53L);
        Mockito.when(nvRepo.findAll()).thenReturn(Collections.emptyList());

        aiService = new AiService(duBaoRepo, nvRepo, phieuRepo, ctRepo, knlRepo, pbRepo);
    }

    @Test
    void rejectsUnrelatedQuestionsExplicitly() {
        String[] unrelated = {
                "y te",
                "Thời tiết hôm nay thế nào?",
                "Cách nấu phở bò ngon nhất",
                "2 + 2 bằng mấy?",
                "Tóm tắt phim Titanic",
                "Nghỉ trưa ăn gì ngon?",
                "Hôm nay giá vàng bao nhiêu?",
                "asdfghjkl"
        };
        for (String q : unrelated) {
            Map<String, Object> execRes = aiService.xuLyChatHrmAi(q, 1, true);
            assertEquals("UNKNOWN", execRes.get("modelType"), "Executive should return UNKNOWN for: " + q);
            String reply = String.valueOf(execRes.get("reply"));
            assertTrue(reply.contains("chưa nhận biết") || reply.contains("không thể trả lời"),
                    "Reply should clearly refuse unrelated question: " + q);

            Map<String, Object> empRes = aiService.xuLyChatHrmAi(q, 1, false);
            assertEquals("UNKNOWN", empRes.get("modelType"), "Employee should return UNKNOWN for: " + q);
        }
    }

    @Test
    void recognizesGreetingsAndSmalltalkWithAndWithoutDiacritics() {
        assertEquals("GENERAL", aiService.xuLyChatHrmAi("Xin chào", 1, true).get("modelType"));
        assertEquals("EMPLOYEE_GENERAL", aiService.xuLyChatHrmAi("hello", 1, false).get("modelType"));
        assertEquals("SMALLTALK", aiService.xuLyChatHrmAi("cam on ban nhieu", 1, false).get("modelType"));
        assertEquals("SMALLTALK", aiService.xuLyChatHrmAi("tam biet", 1, true).get("modelType"));
    }

    @Test
    void recognizesCoreIntentsAndEnforcesRbac() {
        // Không dấu tiếng Việt
        Map<String, Object> att = aiService.xuLyChatHrmAi("quy dinh may cham cong", 1, false);
        assertEquals("ATTENDANCE_GUIDE", att.get("modelType"));
        assertTrue(String.valueOf(att.get("reply")).contains("Máy chấm công"));
        assertTrue(String.valueOf(att.get("reply")).contains("08:00"));
        assertFalse(String.valueOf(att.get("reply")).contains("08:30"));

        Map<String, Object> kpi = aiService.xuLyChatHrmAi("huong dan dat chuan kpi", 1, false);
        assertEquals("KPI_GUIDE", kpi.get("modelType"));

        Map<String, Object> nineBox = aiService.xuLyChatHrmAi("bi quyet dat nhom ngoi sao 9-box", 1, false);
        assertEquals("NINE_BOX", nineBox.get("modelType"));

        // RBAC chặn nhân viên thường xem nghỉ việc / thiên vị / cảm xúc / tổng quan công ty
        assertEquals("SECURITY_RESTRICTED",
                aiService.xuLyChatHrmAi("ai co nguy co nghi viec cao nhat", 1, false).get("modelType"));
        assertEquals("SECURITY_RESTRICTED",
                aiService.xuLyChatHrmAi("kiem tra thien vi diem", 1, false).get("modelType"));
        assertEquals("SECURITY_RESTRICTED",
                aiService.xuLyChatHrmAi("danh gia cam xuc va tinh than cong ty", 1, false).get("modelType"));
        assertEquals("SECURITY_RESTRICTED",
                aiService.xuLyChatHrmAi("tom tat tinh hinh cong ty hom nay", 1, false).get("modelType"));

        // Executive xem được nghỉ việc & tổng quan
        assertEquals("TURNOVER",
                aiService.xuLyChatHrmAi("ai co nguy co nghi viec cao nhat", 1, true).get("modelType"));
    }
}
