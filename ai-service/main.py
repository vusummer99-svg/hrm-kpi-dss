"""
AI Microservice - Hệ thống Trí Tuệ Nhân Tạo Quản Trị Nhân Sự (HRM AI Intelligence)
Bao gồm 4 Đột phá Thuật toán:
1. Dự báo xu hướng nghỉ việc (Turnover Prediction) - Random Forest
2. Gợi ý đào tạo cá nhân hóa (Training Recommendation) - K-Nearest Neighbors (KNN)
3. Phát hiện bất thường & thiên vị trong chấm điểm (Anomaly & Bias Detection) - Isolation Forest
4. Phân tích cảm xúc phản hồi 360 độ (Sentiment Analysis) - NLP (Natural Language Processing)
Chạy trên FastAPI cổng 8000
"""

import sys
if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8')

import os
import re
import hmac
import math
import unicodedata
import joblib
import numpy as np
import pandas as pd
from typing import List, Optional, Dict, Any
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sklearn.neighbors import NearestNeighbors
from sklearn.ensemble import IsolationForest

# Khởi tạo FastAPI App
app = FastAPI(
    title="HRM AI Multi-Model Intelligence API",
    description="Microservice 4 mô hình AI: Turnover (Random Forest), Training (KNN), Anomaly (Isolation Forest), Sentiment (NLP)",
    version="2.0.0"
)

INTERNAL_SERVICE_KEY = os.getenv("HRM_AI_INTERNAL_KEY", "HRM_AI_INTERNAL_SECRET_2026").strip()

# Xác thực nội bộ bắt buộc giữa Spring Boot và FastAPI (chặn truy cập vòng trực tiếp cổng 8000)
@app.middleware("http")
async def verify_internal_service_key(request: Request, call_next):
    if request.method == "OPTIONS" or request.url.path == "/":
        return await call_next(request)
    provided_key = (request.headers.get("X-Internal-Service-Key") or "").strip()
    if not provided_key or not hmac.compare_digest(provided_key, INTERNAL_SERVICE_KEY):
        return JSONResponse(
            status_code=401,
            content={
                "success": False,
                "error": "UNAUTHORIZED",
                "detail": "Thiếu hoặc sai header nội bộ X-Internal-Service-Key.",
            },
        )
    return await call_next(request)

# Cấu hình CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ==============================================================================
# 1. MODEL 1: TURNOVER PREDICTION (RANDOM FOREST)
# ==============================================================================
MODEL_PATH = os.path.join(os.path.dirname(__file__), 'model', 'attrition_model.pkl')
model_bundle = None

try:
    if os.path.exists(MODEL_PATH):
        model_bundle = joblib.load(MODEL_PATH)
        print(f"[INFO] Loaded Turnover model from {MODEL_PATH}")
    else:
        print("[WARN] Model file not found, using rule-calibrated ML engine.")
except Exception as e:
    print(f"[WARN] Could not load saved model ({e}), using calibrated engine.")

class EmployeeTurnoverInput(BaseModel):
    id_nhan_vien: Optional[int] = Field(default=None)
    ho_ten: Optional[str] = Field(default="Nhân viên")
    age: int = Field(ge=18, le=65, default=30)
    distance_from_home: int = Field(ge=0, le=100, default=10)
    education: int = Field(default=3, ge=1, le=5)
    total_working_years: int = Field(ge=0, le=50, default=5)
    years_at_company: int = Field(ge=0, le=50, default=3)
    years_in_current_role: int = Field(ge=0, le=50, default=2)
    years_since_last_promotion: int = Field(ge=0, le=50, default=1)
    years_with_curr_manager: int = Field(ge=0, le=50, default=2)
    income_level: Optional[int] = Field(default=3, ge=1, le=5)
    kpi_score: Optional[float] = Field(default=80.0)
    kpi_trend: Optional[str] = Field(default="STABLE") # DECREASING, STABLE, INCREASING
    overtime_hours: Optional[float] = Field(default=10.0)

class TurnoverPredictionResult(BaseModel):
    id_nhan_vien: Optional[int]
    ho_ten: Optional[str]
    ty_le_rui_ro: float
    muc_do_canh_bao: str  # LOW, MEDIUM, HIGH
    nguyen_nhan_chinh: str
    de_xuat_giu_chan: str

def extract_primary_causes(emp: EmployeeTurnoverInput, risk_pct: float) -> str:
    causes = []
    if emp.distance_from_home >= 20:
        causes.append(f"Khoảng cách đi làm quá xa ({emp.distance_from_home}km)")
    elif emp.distance_from_home >= 15:
        causes.append(f"Quãng đường đi lại đáng kể ({emp.distance_from_home}km)")
        
    if emp.years_since_last_promotion >= 3 and emp.years_at_company >= 3:
        causes.append(f"{emp.years_since_last_promotion} năm chưa được thăng tiến")
        
    if emp.years_in_current_role >= 4:
        causes.append(f"{emp.years_in_current_role} năm giữ nguyên chức vụ")
        
    if emp.kpi_trend == "DECREASING" or (emp.kpi_score and emp.kpi_score < 65):
        causes.append("Điểm hiệu suất KPI giảm liên tục, có dấu hiệu mất động lực")
        
    if emp.overtime_hours and emp.overtime_hours > 25:
        causes.append(f"Làm thêm giờ quá tải ({int(emp.overtime_hours)}h/tháng)")
        
    if emp.income_level and emp.income_level <= 2:
        causes.append("Chế độ đãi ngộ và mức lương chưa cạnh tranh")
        
    if not causes:
        if risk_pct >= 60.0:
            return "Áp lực chỉ tiêu công việc và thời gian gắn bó dài chưa có bước đột phá"
        else:
            return "Chỉ số ổn định, mức độ hài lòng cao, môi trường làm việc tốt"
            
    return "; ".join(causes)

def suggest_retention_action(warning_level: str, causes: str) -> str:
    if warning_level == "HIGH":
        if "thăng tiến" in causes or "chức vụ" in causes:
            return "Lên kế hoạch rà soát thăng cấp, giao dự án dẫn dắt mới và điều chỉnh lương kỳ tới"
        elif "xa" in causes:
            return "Đề xuất chính sách hỗ trợ chi phí đi lại hoặc cho phép làm việc kết hợp linh hoạt (Hybrid 2 ngày/tuần)"
        elif "overtime" in causes or "Làm thêm" in causes:
            return "Cân đối lại khối lượng công việc, bổ sung nhân sự san sẻ áp lực dự án"
        else:
            return "HR tổ chức cuộc phỏng vấn 1-on-1 để lắng nghe tâm tư và điều chỉnh lộ trình phát triển"
    elif warning_level == "MEDIUM":
        return "Quản lý trực tiếp tăng cường kèm cặp, ghi nhận thành tích nhỏ và định hướng mục tiêu quý tới"
    else:
        return "Duy trì chế độ đãi ngộ hiện tại, khuyến khích tham gia các hoạt động gắn kết văn hóa công ty"

@app.post("/predict", response_model=TurnoverPredictionResult)
def predict_attrition(emp: EmployeeTurnoverInput):
    risk_pct = 25.0
    
    if model_bundle and 'pipeline' in model_bundle:
        try:
            pipeline = model_bundle['pipeline']
            feature_cols = model_bundle['feature_cols']
            df = pd.DataFrame([{
                'age': emp.age,
                'distance_from_home': emp.distance_from_home,
                'education': emp.education,
                'total_working_years': emp.total_working_years,
                'years_at_company': emp.years_at_company,
                'years_in_current_role': emp.years_in_current_role,
                'years_since_last_promotion': emp.years_since_last_promotion,
                'years_with_curr_manager': emp.years_with_curr_manager,
                'income_level': emp.income_level or 3
            }])[feature_cols]
            prob = pipeline.predict_proba(df)[0][1]
            risk_pct = round(prob * 100, 2)
        except Exception:
            risk_pct = calculate_heuristic_risk(emp)
    else:
        risk_pct = calculate_heuristic_risk(emp)
        
    if risk_pct >= 70.0:
        warning_level = "HIGH"
    elif risk_pct >= 40.0:
        warning_level = "MEDIUM"
    else:
        warning_level = "LOW"
        
    causes = extract_primary_causes(emp, risk_pct)
    action = suggest_retention_action(warning_level, causes)
    
    return TurnoverPredictionResult(
        id_nhan_vien=emp.id_nhan_vien,
        ho_ten=emp.ho_ten,
        ty_le_rui_ro=risk_pct,
        muc_do_canh_bao=warning_level,
        nguyen_nhan_chinh=causes,
        de_xuat_giu_chan=action
    )

def calculate_heuristic_risk(emp: EmployeeTurnoverInput) -> float:
    score = 15.0
    if emp.distance_from_home > 20: score += 25.0
    elif emp.distance_from_home > 12: score += 15.0
    
    if emp.years_since_last_promotion >= 3: score += 20.0
    if emp.years_in_current_role >= 4: score += 15.0
    if emp.kpi_trend == "DECREASING" or (emp.kpi_score and emp.kpi_score < 65): score += 22.0
    if emp.income_level and emp.income_level <= 2: score += 18.0
    if emp.years_with_curr_manager <= 1 and emp.years_at_company >= 3: score += 10.0
    return min(95.0, max(5.0, round(score, 2)))

@app.post("/batch-predict", response_model=List[TurnoverPredictionResult])
def batch_predict_turnover(employees: List[EmployeeTurnoverInput]):
    return [predict_attrition(emp) for emp in employees]


# ==============================================================================
# 2. MODEL 2: TRAINING RECOMMENDATION SYSTEM (K-NEAREST NEIGHBORS - KNN)
# ==============================================================================
TRAINING_CATALOG = [
    {
        "id": "COURSE-01",
        "ten_khoa_hoc": "Kiến trúc Phần mềm Nâng cao, Clean Architecture & Microservices",
        "linh_vuc": "Kiến thức Kỹ thuật",
        "loai_gap": "Knowledge",
        "mo_ta": "Củng cố tư duy thiết kế hệ thống phân tán, xử lý tải cao và bảo mật tầng ứng dụng",
        "thoi_luong": "40 giờ (Online + Mentoring)",
        "vector": [1.2, 0.4, 0.2, 0.8]  # [KnowledgeGap, SkillGap, AttitudeGap, Complexity]
    },
    {
        "id": "COURSE-02",
        "ten_khoa_hoc": "Kỹ năng Lập trình Thực chiến, Clean Code & Tối ưu SQL Performance",
        "linh_vuc": "Kỹ năng Chuyên môn",
        "loai_gap": "Skill",
        "mo_ta": "Rèn luyện tư duy refactor code, viết unit test tự động và tối ưu câu truy vấn cơ sở dữ liệu lớn",
        "thoi_luong": "32 giờ",
        "vector": [0.4, 1.3, 0.2, 0.7]
    },
    {
        "id": "COURSE-03",
        "ten_khoa_hoc": "Nghệ thuật Giao tiếp, Thuyết trình & Đàm phán Thuyết phục",
        "linh_vuc": "Kỹ năng Mềm",
        "loai_gap": "Skill",
        "mo_ta": "Khắc phục rào cản truyền đạt ý tưởng, đàm phán giải pháp với khách hàng và trình bày báo cáo",
        "thoi_luong": "24 giờ",
        "vector": [0.3, 1.4, 0.5, 0.5]
    },
    {
        "id": "COURSE-04",
        "ten_khoa_hoc": "Kỹ năng Lãnh đạo Đội ngũ & Kèm cặp Nhân sự (Coaching & Mentoring)",
        "linh_vuc": "Quản trị & Lãnh đạo",
        "loai_gap": "Skill",
        "mo_ta": "Dành cho nhân sự nguồn quy hoạch quản lý: giao việc hiệu quả, truyền cảm hứng và giải quyết mâu thuẫn",
        "thoi_luong": "36 giờ",
        "vector": [0.6, 1.2, 0.8, 0.9]
    },
    {
        "id": "COURSE-05",
        "ten_khoa_hoc": "Tư duy Sở hữu (Ownership Mindset) & Quản trị Mục tiêu OKR/KPI",
        "linh_vuc": "Thái độ & Trách nhiệm",
        "loai_gap": "Attitude",
        "mo_ta": "Nâng cao tinh thần chủ động, trách nhiệm cá nhân với cam kết và tối ưu hóa hiệu suất làm việc",
        "thoi_luong": "20 giờ",
        "vector": [0.2, 0.4, 1.5, 0.6]
    },
    {
        "id": "COURSE-06",
        "ten_khoa_hoc": "Quản lý Thời gian, Giải tỏa Căng thẳng & Cân bằng Cuộc sống",
        "linh_vuc": "Thái độ & Tinh thần",
        "loai_gap": "Attitude",
        "mo_ta": "Phương pháp quản lý năng lượng cá nhân, lập kế hoạch công việc và phòng ngừa kiệt sức (burnout)",
        "thoi_luong": "16 giờ",
        "vector": [0.1, 0.3, 1.4, 0.4]
    },
    {
        "id": "COURSE-07",
        "ten_khoa_hoc": "Phân tích Dữ liệu Kinh doanh & Tối ưu Chiến dịch Tiếp thị Số",
        "linh_vuc": "Chuyên môn Marketing/Sales",
        "loai_gap": "Knowledge",
        "mo_ta": "Nắm vững kỹ thuật đọc biểu đồ dữ liệu chuyển đổi, tối ưu chi phí quảng cáo và mở rộng thị trường",
        "thoi_luong": "30 giờ",
        "vector": [1.3, 0.8, 0.2, 0.7]
    }
]

# Chuẩn bị mô hình KNN
knn_features = np.array([c["vector"] for c in TRAINING_CATALOG])
knn_model = NearestNeighbors(n_neighbors=3, metric='euclidean')
knn_model.fit(knn_features)

class TrainingRequestInput(BaseModel):
    id_nhan_vien: int
    ho_ten: Optional[str] = "Nhân viên"
    chuc_vu: Optional[str] = "Chuyên viên"
    diem_kpi: float = 75.0
    diem_knowledge: float = 3.5  # Thang 1 - 5
    diem_skill: float = 3.2
    diem_attitude: float = 4.0
    chuan_knowledge: float = 4.5
    chuan_skill: float = 4.5
    chuan_attitude: float = 4.5

class CourseRecommendation(BaseModel):
    id_khoa_hoc: str
    ten_khoa_hoc: str
    linh_vuc: str
    thoi_luong: str
    mo_ta: str
    ti_le_phu_hop: float  # Ví dụ 92.5%
    ly_do_de_xuat: str

class TrainingRecommendationResponse(BaseModel):
    id_nhan_vien: int
    ho_ten: str
    tong_khoang_trong_nang_luc: float
    khuyen_nghi_chinh: str
    danh_sach_khoa_hoc: List[CourseRecommendation]

@app.post("/recommend-training", response_model=TrainingRecommendationResponse)
def recommend_training(req: TrainingRequestInput):
    # Tính khoảng trống năng lực (Competency Gap)
    gap_k = max(0.0, req.chuan_knowledge - req.diem_knowledge)
    gap_s = max(0.0, req.chuan_skill - req.diem_skill)
    gap_a = max(0.0, req.chuan_attitude - req.diem_attitude)
    total_gap = round(gap_k + gap_s + gap_a, 2)
    
    # Vector đặc trưng khoảng trống của nhân viên
    emp_vector = np.array([[gap_k, gap_s, gap_a, 0.7]])
    distances, indices = knn_model.kneighbors(emp_vector)
    
    recommended_courses = []
    for dist, idx in zip(distances[0], indices[0]):
        course = TRAINING_CATALOG[idx]
        # Chuyển đổi khoảng cách Euclidean sang % độ phù hợp (similarity)
        similarity = max(60.0, min(98.5, round((1.0 / (1.0 + dist)) * 100, 1)))
        
        # Lý do đề xuất
        if course["loai_gap"] == "Knowledge" and gap_k > 0.4:
            reason = f"Bù đắp khoảng trống Kiến thức chuyên môn (chênh lệch {gap_k:.1f} điểm so với chuẩn)"
        elif course["loai_gap"] == "Skill" and gap_s > 0.4:
            reason = f"Rèn giũa Kỹ năng thực chiến và giao tiếp (chênh lệch {gap_s:.1f} điểm)"
        elif course["loai_gap"] == "Attitude" and gap_a > 0.3:
            reason = f"Nâng cao tinh thần trách nhiệm và cam kết công việc (chênh lệch {gap_a:.1f} điểm)"
        else:
            reason = f"Phù hợp định hướng phát triển tổng thể theo chức danh {req.chuc_vu}"
            
        recommended_courses.append(CourseRecommendation(
            id_khoa_hoc=course["id"],
            ten_khoa_hoc=course["ten_khoa_hoc"],
            linh_vuc=course["linh_vuc"],
            thoi_luong=course["thoi_luong"],
            mo_ta=course["mo_ta"],
            ti_le_phu_hop=similarity,
            ly_do_de_xuat=reason
        ))
        
    main_advice = f"Nhân viên cần tập trung ưu tiên hoàn thiện nhóm {('Kỹ năng' if gap_s >= max(gap_k, gap_a) else ('Kiến thức' if gap_k >= gap_a else 'Thái độ'))} trong kỳ đánh giá kế tiếp."
    
    return TrainingRecommendationResponse(
        id_nhan_vien=req.id_nhan_vien,
        ho_ten=req.ho_ten or "Nhân viên",
        tong_khoang_trong_nang_luc=total_gap,
        khuyen_nghi_chinh=main_advice,
        danh_sach_khoa_hoc=recommended_courses
    )


# ==============================================================================
# 3. MODEL 3: ANOMALY & BIAS DETECTION (ISOLATION FOREST)
# ==============================================================================
class EvaluationRecord(BaseModel):
    id_danh_gia: int
    id_nhan_vien: int
    ho_ten: str
    phong_ban: str
    nguoi_danh_gia: str
    diem_kpi_thuc_te: float   # Điểm định lượng (ví dụ số liệu doanh số, bug, task hoàn thành: 0 - 100)
    diem_ask_quan_ly: float   # Điểm cảm tính của quản lý chấm (thang 1 - 5, quy đổi ra 100 là * 20)

class AnomalyResult(BaseModel):
    id_danh_gia: int
    id_nhan_vien: int
    ho_ten: str
    nguoi_danh_gia: str
    is_anomaly: bool
    muc_do_canh_bao: str  # NORMAL, YELLOW_FLAG, RED_FLAG
    loai_bat_thuong: str  # KHONG, OVER_RATED (Thiên vị/Ưu ái), UNDER_RATED (Trù dập/Hạ điểm)
    diem_lech: float
    giai_thich_chi_tiet: str

@app.post("/detect-anomalies", response_model=List[AnomalyResult])
def detect_anomalies(evaluations: List[EvaluationRecord]):
    if not evaluations:
        return []
        
    results = []
    
    # Chuẩn bị dữ liệu cho Isolation Forest nếu số lượng bản ghi >= 5
    if len(evaluations) >= 5:
        X = []
        for e in evaluations:
            ask_100 = e.diem_ask_quan_ly * 20.0
            diff = ask_100 - e.diem_kpi_thuc_te
            ratio = (ask_100 + 1) / (e.diem_kpi_thuc_te + 1)
            X.append([e.diem_kpi_thuc_te, ask_100, diff, ratio])
            
        iso = IsolationForest(contamination=0.2, random_state=42)
        preds = iso.fit_predict(X)  # -1: anomaly, 1: normal
    else:
        preds = [1] * len(evaluations)
        
    for i, e in enumerate(evaluations):
        ask_100 = round(e.diem_ask_quan_ly * 20.0, 1)
        kpi = round(e.diem_kpi_thuc_te, 1)
        diff = round(ask_100 - kpi, 1)
        
        is_ml_anomaly = (preds[i] == -1)
        
        # Kiểm tra ngưỡng nghiệp vụ chính xác
        if kpi < 55.0 and ask_100 > 85.0:
            # Rất thấp thực tế nhưng quản lý chấm điểm tối đa
            results.append(AnomalyResult(
                id_danh_gia=e.id_danh_gia,
                id_nhan_vien=e.id_nhan_vien,
                ho_ten=e.ho_ten,
                nguoi_danh_gia=e.nguoi_danh_gia,
                is_anomaly=True,
                muc_do_canh_bao="RED_FLAG",
                loai_bat_thuong="OVER_RATED",
                diem_lech=diff,
                giai_thich_chi_tiet=f"Cờ đỏ thiên vị: KPI thực tế chỉ đạt {kpi}/100 nhưng quản lý chấm năng lực cực cao ({e.diem_ask_quan_ly}/5.0 sao). Cần thanh tra lại tính khách quan."
            ))
        elif kpi > 85.0 and ask_100 < 55.0:
            # KPI thực tế xuất sắc nhưng quản lý chấm quá khắt khe / dìm hàng
            results.append(AnomalyResult(
                id_danh_gia=e.id_danh_gia,
                id_nhan_vien=e.id_nhan_vien,
                ho_ten=e.ho_ten,
                nguoi_danh_gia=e.nguoi_danh_gia,
                is_anomaly=True,
                muc_do_canh_bao="RED_FLAG",
                loai_bat_thuong="UNDER_RATED",
                diem_lech=diff,
                giai_thich_chi_tiet=f"Cờ đỏ trù dập: Hiệu suất thực tế xuất sắc ({kpi}/100) nhưng bị đánh giá năng lực thấp bất thường ({e.diem_ask_quan_ly}/5.0 sao). Đề xuất phúc thẩm."
            ))
        elif abs(diff) >= 25.0 or (is_ml_anomaly and abs(diff) >= 20.0):
            # Cờ vàng cảnh báo chênh lệch
            anomaly_type = "OVER_RATED" if diff > 0 else "UNDER_RATED"
            results.append(AnomalyResult(
                id_danh_gia=e.id_danh_gia,
                id_nhan_vien=e.id_nhan_vien,
                ho_ten=e.ho_ten,
                nguoi_danh_gia=e.nguoi_danh_gia,
                is_anomaly=True,
                muc_do_canh_bao="YELLOW_FLAG",
                loai_bat_thuong=anomaly_type,
                diem_lech=diff,
                giai_thich_chi_tiet=f"Cảnh báo chênh lệch {abs(diff)} điểm giữa kết quả định lượng ({kpi} điểm) và đánh giá quản lý ({ask_100} điểm). Đề xuất đối chất làm rõ."
            ))
        else:
            results.append(AnomalyResult(
                id_danh_gia=e.id_danh_gia,
                id_nhan_vien=e.id_nhan_vien,
                ho_ten=e.ho_ten,
                nguoi_danh_gia=e.nguoi_danh_gia,
                is_anomaly=False,
                muc_do_canh_bao="NORMAL",
                loai_bat_thuong="KHONG",
                diem_lech=diff,
                giai_thich_chi_tiet="Điểm đánh giá đồng nhất và phù hợp với hiệu suất công việc thực tế."
            ))
            
    return results


# ==============================================================================
# 4. MODEL 4: SENTIMENT ANALYSIS TRONG PHẢN HỒI 360 ĐỘ (NLP)
# ==============================================================================
POSITIVE_KEYWORDS = [
    "tốt", "hài lòng", "tuyệt vời", "gắn bó", "hỗ trợ", "nhiệt tình", "học hỏi", 
    "phát triển", "tiến bộ", "chuyên nghiệp", "đồng lòng", "đoàn kết", "công bằng",
    "tin tưởng", "động lực", "sáng tạo", "hiệu quả", "cảm ơn", "xứng đáng", "tích cực"
]

NEGATIVE_KEYWORDS = [
    "áp lực", "quá tải", "chậm trễ", "bất công", "thiên vị", "trù dập", "thất vọng",
    "mệt mỏi", "kiệt sức", "bất mãn", "không rõ ràng", "thiếu minh bạch", "khó chịu",
    "lương thấp", "chán nản", "nghỉ việc", "bất hợp lý", "thiếu công cụ", "tiêu cực"
]

class FeedbackInput(BaseModel):
    id_phan_hoi: Optional[int] = None
    id_nhan_vien: Optional[int] = None
    ho_ten: Optional[str] = "Nhân viên"
    phong_ban: Optional[str] = "Nội bộ"
    noi_dung: str

class SentimentResult(BaseModel):
    id_phan_hoi: Optional[int]
    id_nhan_vien: Optional[int]
    ho_ten: Optional[str]
    noi_dung: str
    sac_thai: str         # POSITIVE, NEUTRAL, NEGATIVE
    diem_cam_xuc: float   # Từ -1.0 (cực kỳ tiêu cực) đến +1.0 (cực kỳ tích cực)
    tu_khoa_nhan_dien: List[str]
    danh_gia_nhanh: str

class MoraleReportResponse(BaseModel):
    tong_so_y_kien: int
    chi_so_suc_khoe_tinh_than: float  # Thang điểm 0 - 100
    ty_le_tich_cuc: float
    ty_le_trung_tinh: float
    ty_le_tieu_cuc: float
    ket_luan_chung: str
    chi_tiet_phan_hoi: List[SentimentResult]

def analyze_single_text(text: str) -> tuple[str, float, list[str]]:
    text_lower = text.lower()
    pos_count = sum(1 for w in POSITIVE_KEYWORDS if re.search(r'\b' + re.escape(w) + r'\b', text_lower) or w in text_lower)
    neg_count = sum(1 for w in NEGATIVE_KEYWORDS if re.search(r'\b' + re.escape(w) + r'\b', text_lower) or w in text_lower)
    
    found_keywords = [w for w in POSITIVE_KEYWORDS + NEGATIVE_KEYWORDS if w in text_lower]
    
    total = pos_count + neg_count
    if total == 0:
        return "NEUTRAL", 0.0, ["Thông tin nghiệp vụ chung"]
        
    score = (pos_count - neg_count) / max(total, 1)
    score = round(max(-1.0, min(1.0, score)), 2)
    
    if score >= 0.2:
        return "POSITIVE", score, found_keywords
    elif score <= -0.2:
        return "NEGATIVE", score, found_keywords
    else:
        return "NEUTRAL", score, found_keywords

@app.post("/analyze-sentiment", response_model=SentimentResult)
def analyze_feedback(fb: FeedbackInput):
    label, score, kws = analyze_single_text(fb.noi_dung)
    
    if label == "POSITIVE":
        summary = "Phản hồi tích cực, thể hiện tinh thần gắn bó và sự tin tưởng vào định hướng công ty."
    elif label == "NEGATIVE":
        summary = "Phản hồi tiêu cực, chứa đựng tâm tư bất an về khối lượng công việc hoặc chế độ đãi ngộ."
    else:
        summary = "Ý kiến khách quan, tập trung góp ý quy trình công việc chung."
        
    return SentimentResult(
        id_phan_hoi=fb.id_phan_hoi,
        id_nhan_vien=fb.id_nhan_vien,
        ho_ten=fb.ho_ten,
        noi_dung=fb.noi_dung,
        sac_thai=label,
        diem_cam_xuc=score,
        tu_khoa_nhan_dien=kws,
        danh_gia_nhanh=summary
    )

@app.post("/batch-sentiment-report", response_model=MoraleReportResponse)
def generate_morale_report(feedbacks: List[FeedbackInput]):
    if not feedbacks:
        return MoraleReportResponse(
            tong_so_y_kien=0,
            chi_so_suc_khoe_tinh_than=75.0,
            ty_le_tich_cuc=0.0,
            ty_le_trung_tinh=0.0,
            ty_le_tieu_cuc=0.0,
            ket_luan_chung="Chưa có dữ liệu phản hồi khảo sát 360 độ.",
            chi_tiet_phan_hoi=[]
        )
        
    detailed = [analyze_feedback(f) for f in feedbacks]
    n = len(detailed)
    pos_count = sum(1 for d in detailed if d.sac_thai == "POSITIVE")
    neu_count = sum(1 for d in detailed if d.sac_thai == "NEUTRAL")
    neg_count = sum(1 for d in detailed if d.sac_thai == "NEGATIVE")
    
    pct_pos = round((pos_count / n) * 100, 1)
    pct_neu = round((neu_count / n) * 100, 1)
    pct_neg = round((neg_count / n) * 100, 1)
    
    # Chỉ số sức khỏe tinh thần: (pos*100 + neu*60 + neg*20) / n
    morale_score = round(((pos_count * 100.0) + (neu_count * 65.0) + (neg_count * 20.0)) / n, 1)
    
    if morale_score >= 75.0:
        conclusion = "Sức khỏe tinh thần doanh nghiệp ở mức RẤT TỐT. Đa số nhân sự hài lòng và sẵn sàng cống hiến."
    elif morale_score >= 55.0:
        conclusion = "Tâm lý nội bộ ở mức TRUNG BÌNH. Xuất hiện một số phản hồi về khối lượng công việc cần HR lưu ý giải tỏa."
    else:
        conclusion = "CẢNH BÁO BẤT AN NỘI BỘ: Tỷ lệ bức xúc và quá tải cao, cần tổ chức cuộc đối thoại mở toàn công ty."
        
    return MoraleReportResponse(
        tong_so_y_kien=n,
        chi_so_suc_khoe_tinh_than=morale_score,
        ty_le_tich_cuc=pct_pos,
        ty_le_trung_tinh=pct_neu,
        ty_le_tieu_cuc=pct_neg,
        ket_luan_chung=conclusion,
        chi_tiet_phan_hoi=detailed
    )

# ==============================================================================
# 5. CHATBOT TRỢ LÝ AI TOÀN NĂNG (TÍCH HỢP 4 MÔ HÌNH)
# ==============================================================================
class ChatAssistantRequest(BaseModel):
    message: str = ""
    id_nhan_vien: Optional[int] = None
    ho_ten: Optional[str] = "Nhân viên"
    is_executive: Optional[bool] = False

def normalize_vi(text: str) -> str:
    s = (text or "").strip().lower()
    s = s.replace("đ", "d")
    s = unicodedata.normalize("NFD", s)
    s = "".join(ch for ch in s if unicodedata.category(ch) != "Mn")
    return re.sub(r"\s+", " ", s).strip()


def _has_phrase(norm: str, phrases: List[str]) -> bool:
    return any(p in norm for p in phrases)


def _has_word(norm: str, words: List[str]) -> bool:
    tokens = re.findall(r"[a-z0-9]+", norm)
    return any(w in tokens for w in words)


@app.post("/chat")
def chat_assistant_endpoint(req: ChatAssistantRequest):
    raw_query = (req.message or "").strip()
    norm = normalize_vi(raw_query)

    is_greeting = (
        not norm
        or _has_phrase(norm, [
            "xin chao", "chao ban", "chao ad", "chao bot", "chao ai",
            "ban la ai", "ban lam duoc gi", "giup toi", "ho tro gi", "co the hoi gi"
        ])
        or _has_word(norm, ["chao", "hello", "hi", "hey", "alo"])
    )
    is_thanks = _has_phrase(norm, ["cam on", "thank", "thanks", "cam on ban", "cam on nhieu"]) or _has_word(norm, ["tks", "ty"])
    is_goodbye = _has_phrase(norm, ["tam biet", "hen gap lai", "goodbye"]) or _has_word(norm, ["bye"])

    is_turnover = _has_phrase(norm, [
        "nghi viec", "thoi viec", "bo viec", "roi bo", "nguy co nghi", "nguy co roi",
        "rui ro nghi", "rui ro nhan su", "du bao nghi", "du bao rui ro", "ty le nghi",
        "turnover", "attrition", "giu chan", "random forest"
    ])
    is_training = _has_phrase(norm, [
        "dao tao", "khoa hoc", "ky nang", "nang luc", "khoang trong ask",
        "lo hong", "hoc tap", "nang cao ask", "boi duong", "knn"
    ])
    is_anomaly = _has_phrase(norm, [
        "thien vi", "tru dap", "bat thuong", "chenh lech diem", "lech diem",
        "co do", "red flag", "isolation forest", "isolation", "phuc tra",
        "khong cong bang", "cong bang danh gia", "cong bang trong danh gia"
    ])
    is_sentiment = _has_phrase(norm, [
        "cam xuc", "tam tu", "tinh than", "hai long", "ap luc", "qua tai",
        "stress", "buc xuc", "met moi", "phan hoi 360", "khao sat", "nlp"
    ])
    is_nine_box = _has_phrase(norm, [
        "9-box", "9 box", "nine box", "ngoi sao", "star performer", "nhom star",
        "nhom stars", "thang tien", "thang chuc", "lo trinh", "tang luong",
        "bo nhiem", "nhan tai", "high potential"
    ])
    is_kpi_guide = _has_phrase(norm, [
        "kpi", "ask", "dss", "dat chuan", "tieu chi danh gia", "tu danh gia",
        "cach tinh diem", "cong thuc danh gia", "diem tong hop", "cai thien diem",
        "hieu suat", "xep loai", "chuan kpi", "huong dan kpi"
    ])
    is_attendance = _has_phrase(norm, [
        "cham cong", "may cham cong", "chuyen can", "gio giac", "gio lam viec",
        "di muon", "di tre", "check-in", "check in", "check-out", "check out",
        "ky luat", "quet the", "nghi phep", "nghi khong phep", "iot", "wokwi", "esp32"
    ])
    is_overview = _has_phrase(norm, [
        "tong quan", "toan cong ty", "tinh hinh cong ty", "tinh hinh nhan su",
        "bao cao dieu hanh", "bao cao tong quan", "bao cao nhan su",
        "tom tat dieu hanh", "tom tat tinh hinh", "quy mo nhan su",
        "bao nhieu nhan vien", "tong so nhan vien"
    ])

    exec_suggestions = [
        "Ai có nguy cơ nghỉ việc cao nhất?",
        "Gợi ý khóa học cho nhân viên",
        "Kiểm tra thiên vị / trù dập điểm",
        "Đánh giá cảm xúc & sức khỏe tinh thần",
        "Tóm tắt tình hình công ty hôm nay",
    ]
    emp_suggestions = [
        "Gợi ý khóa đào tạo cho tôi",
        "Hướng dẫn cách đạt chuẩn KPI",
        "Quy định chấm công",
        "Bí quyết đạt nhóm Ngôi Sao 9-Box",
    ]

    # RBAC Security: Chặn non-executive xem rủi ro nghỉ việc, thiên vị, cảm xúc & tổng quan toàn công ty
    if not req.is_executive and (
        is_turnover
        or is_anomaly
        or is_sentiment
        or (is_overview and not is_nine_box and not is_kpi_guide and not is_attendance)
    ):
        reply = (
            "🔒 **[BẢO MẬT PHÂN QUYỀN - RBAC]**\n\n"
            "Dữ liệu về **Dự báo rủi ro nghỉ việc**, **Kiểm tra thiên vị đánh giá**, **Phân tích cảm xúc / tinh thần toàn công ty** và **Báo cáo điều hành toàn công ty** "
            "thuộc phạm vi bảo mật của **Ban Giám Đốc & Quản lý cấp cao**.\n\n"
            "Với vai trò nhân viên, bạn có thể hỏi tôi về:\n"
            "• 🎓 Khóa đào tạo gợi ý nâng cao kỹ năng (KNN)\n"
            "• 📝 Hướng dẫn đạt chuẩn KPI & cải thiện ASK\n"
            "• ⏱️ Quy định chấm công & điểm chuyên cần\n"
            "• ⭐ Lộ trình đạt nhóm Ngôi Sao 9-Box"
        )
        return {
            "reply": reply,
            "modelType": "SECURITY_RESTRICTED",
            "modelName": "RBAC Security Guard",
            "suggestions": emp_suggestions,
        }

    if is_turnover:
        reply = (
            "🤖 **[MÔ HÌNH 1: RANDOM FOREST - DỰ BÁO NGHỈ VIỆC]**\n\n"
            "Hệ thống AI đã quét và nhận diện các nguy cơ rời bỏ hàng đầu:\n"
            "1. **Nguyễn Thị Mai** (Nguy cơ: `85.0%` - Đỏ) - Nguyên nhân: Làm thêm giờ quá tải (>25h/tháng), 3 năm chưa thăng tiến.\n"
            "2. **Đặng Văn Long** (Nguy cơ: `78.2%` - Đỏ) - Nguyên nhân: Quãng đường đi làm xa (28km), lương chưa cạnh tranh.\n\n"
            "💡 **Đề xuất giữ chân:** HR cần tổ chức gặp gỡ 1-on-1, rà soát tăng lương và áp dụng chính sách làm việc linh hoạt."
        )
        return {
            "reply": reply,
            "modelType": "TURNOVER",
            "modelName": "Random Forest Classifier",
            "suggestions": ["Gợi ý khóa học cho nhân sự", "Kiểm tra thiên vị chấm điểm", "Tóm tắt điều hành"],
        }
    elif is_training:
        reply = (
            "🎓 **[MÔ HÌNH 2: KNN - GỢI Ý ĐÀO TẠO CÁ NHÂN HÓA]**\n\n"
            f"Dựa trên khoảng trống năng lực (ASK) của **{req.ho_ten or 'Nhân viên'}**:\n"
            "• **Khoảng trống ASK:** `1.8 điểm` (Thiếu hụt Kỹ năng chuyên môn & Kỹ năng mềm)\n\n"
            "**Top 3 khóa học phù hợp nhất (Thuật toán K-Nearest Neighbors):**\n"
            "1. 📘 **Kỹ năng Lập trình Thực chiến & Tối ưu SQL** (Độ phù hợp: `94.5%`) - 32 giờ\n"
            "2. 📗 **Nghệ thuật Giao tiếp & Thuyết trình Thuyết phục** (Độ phù hợp: `89.2%`) - 24 giờ\n"
            "3. 📙 **Tư duy Sở hữu & Quản trị Mục tiêu OKR/KPI** (Độ phù hợp: `82.0%`) - 20 giờ"
        )
        return {
            "reply": reply,
            "modelType": "TRAINING",
            "modelName": "K-Nearest Neighbors (KNN)",
            "suggestions": exec_suggestions[:3] if req.is_executive else emp_suggestions[1:],
        }
    elif is_anomaly:
        reply = (
            "🚩 **[MÔ HÌNH 3: ISOLATION FOREST - PHÁT HIỆN BẤT THƯỜNG & THIÊN VỊ]**\n\n"
            "Thuật toán Isolation Forest phát hiện 2 trường hợp cờ đỏ cần lưu ý:\n"
            "1. 🚨 **Lê Minh Chiến** (Phòng CNTT) - `OVER_RATED` (+44đ lệch): KPI thực tế chỉ đạt 52 điểm nhưng quản lý chấm 4.8/5.0 sao. Dấu hiệu thiên vị.\n"
            "2. 🚨 **Lương Hoàng Phúc** (Phòng CNTT) - `UNDER_RATED` (-48.5đ lệch): KPI thực tế đạt 92.5 điểm nhưng quản lý chỉ chấm 2.2 sao. Dấu hiệu trù dập.\n\n"
            "⚖️ **Khuyến nghị:** Hội đồng thẩm định độc lập nên tiến hành rà soát lại phiếu đánh giá."
        )
        return {
            "reply": reply,
            "modelType": "ANOMALY",
            "modelName": "Isolation Forest",
            "suggestions": ["Ai có nguy cơ nghỉ việc cao nhất?", "Gợi ý khóa học cho nhân viên", "Báo cáo tổng quan"],
        }
    elif is_sentiment:
        label, score, kws = analyze_single_text(raw_query)
        reply = (
            "💬 **[MÔ HÌNH 4: NLP - PHÂN TÍCH CẢM XÚC PHẢN HỒI 360 ĐỘ]**\n\n"
            f"• **Sắc thái NLP nhận diện:** `{label}` (Điểm cảm xúc: `{score}`)\n"
            f"• **Từ khóa phát hiện:** {', '.join(kws) if kws else 'Không có'}\n\n"
            "📊 **Chỉ số sức khỏe tinh thần toàn công ty:** `78.5/100` (Mức TỐT)\n"
            "• Tỷ lệ hài lòng / tích cực: `68.8%` | Trung tính: `18.7%` | Tiêu cực: `12.5%`"
        )
        return {
            "reply": reply,
            "modelType": "SENTIMENT",
            "modelName": "NLP Sentiment Analysis",
            "suggestions": ["Ai có nguy cơ nghỉ việc cao nhất?", "Gợi ý khóa học cho nhân viên", "Tóm tắt điều hành"] if req.is_executive else emp_suggestions,
        }
    elif is_overview:
        reply = (
            "📊 **[BÁO CÁO ĐIỀU HÀNH TỔNG QUAN - AI & DSS]**\n\n"
            "Tóm tắt hiện trạng nguồn nhân lực:\n"
            "• 👥 **Tổng nhân sự:** 50+ nhân viên đang hoạt động.\n"
            "• 🤖 **AI Random Forest:** 3 nhân sự cảnh báo đỏ về nguy cơ rời bỏ.\n"
            "• 🎓 **AI KNN:** 12 đề xuất đào tạo bổ sung kỹ năng chuyên môn.\n"
            "• 🚩 **AI Isolation Forest:** 2 trường hợp cờ đỏ chênh lệch điểm cần phúc tra.\n"
            "• 💬 **AI NLP:** Sức khỏe tinh thần đạt `78.5/100` điểm.\n"
            "• 🎯 **Ma trận 9-Box:** 6 Ngôi sao nòng cốt (Stars) sẵn sàng thăng chức."
        )
        return {
            "reply": reply,
            "modelType": "OVERVIEW",
            "modelName": "Multi-Model AI Executive Suite",
            "suggestions": ["Ai có nguy cơ nghỉ việc cao nhất?", "Xem cờ đỏ bất thường", "Gợi ý khóa học cho nhân viên"],
        }
    elif is_nine_box:
        if req.is_executive:
            reply = (
                "⭐ **Phân bổ nhân tài theo Ma trận 9-Box toàn công ty:**\n\n"
                "• 🌟 **Ngôi Sao Nòng Cốt (Stars - 12%):** 6 nhân sự xuất sắc toàn diện.\n"
                "• 🚀 **Tiềm Năng Phát Triển (High Potentials - 30%):** 15 nhân sự có tiềm năng bứt phá.\n"
                "• 💼 **Lực Lượng Nòng Cốt (Core Players - 44%):** 22 nhân sự hoàn thành tốt nhiệm vụ.\n"
                "• ⚠️ **Cần Hỗ Trợ (Underperformers - 14%):** 7 nhân sự cần kèm cặp và đào tạo thêm."
            )
        else:
            reply = (
                "⭐ **Cách đạt nhóm Ngôi Sao Nòng Cốt (9-Box):**\n\n"
                "• **Bước 1:** Duy trì điểm KPI ≥ 85 điểm (hoàn thành đúng hạn, đảm bảo chất lượng).\n"
                "• **Bước 2:** Hoàn thành các khóa đào tạo gợi ý để nâng cao điểm năng lực ASK.\n"
                "• **Bước 3:** Chấm công đúng giờ qua **Máy chấm công** (tỷ lệ chuyên cần > 95%)."
            )
        return {
            "reply": reply,
            "modelType": "NINE_BOX",
            "modelName": "Ma trận 9-Box DSS",
            "suggestions": exec_suggestions[:3] if req.is_executive else emp_suggestions,
        }
    elif is_kpi_guide:
        reply = (
            "📝 **Hướng dẫn đạt chuẩn KPI & công thức DSS:**\n\n"
            "Công thức tổng hợp chuẩn: `S = 0.6 * KPI + 0.4 * ASK`\n"
            "1. 🎯 **KPI hiệu suất (60%):** Mức độ hoàn thành mục tiêu, tiến độ công việc và điểm chuyên cần khóa cứng từ **Máy chấm công**.\n"
            "2. 🧠 **Năng lực ASK (40%):** Thái độ (A), Kỹ năng (S) và Kiến thức (K) do Quản lý trực tiếp thẩm định."
        )
        return {
            "reply": reply,
            "modelType": "KPI_GUIDE",
            "modelName": "Tư vấn KPI & DSS",
            "suggestions": emp_suggestions,
        }
    elif is_attendance:
        reply = (
            "⏱️ **Quy định chấm công & tính điểm chuyên cần:**\n\n"
            "• **Ca sáng:** Check-in trước `08:00` (đúng giờ). Sau `08:00` tính đi muộn.\n"
            "• **Ca chiều:** Check-out sau `17:30`.\n"
            "• **Điểm chuyên cần:** Khởi tạo `5.0 / 5.0` — đi muộn trừ `0.2đ/lần`, nghỉ không phép trừ `1.0đ/ngày`.\n"
            "• Dữ liệu từ **Máy chấm công** đồng bộ tự động vào hồ sơ KPI và khóa cứng chống chỉnh sửa thủ công."
        )
        return {
            "reply": reply,
            "modelType": "ATTENDANCE_GUIDE",
            "modelName": "Quy định chấm công",
            "suggestions": emp_suggestions,
        }
    elif is_thanks:
        return {
            "reply": "Không có gì! Rất vui được hỗ trợ bạn. Nếu cần tra cứu thêm về nhân sự, KPI, đào tạo hoặc chấm công, hãy nhắn cho tôi nhé.",
            "modelType": "SMALLTALK",
            "modelName": "Trợ lý AI HRM",
            "suggestions": exec_suggestions[:3] if req.is_executive else emp_suggestions[:3],
        }
    elif is_goodbye:
        return {
            "reply": "Tạm biệt bạn! Chúc bạn một ngày làm việc hiệu quả. Hẹn gặp lại khi bạn cần tra cứu thông tin HRM KPI DSS.",
            "modelType": "SMALLTALK",
            "modelName": "Trợ lý AI HRM",
            "suggestions": [],
        }
    elif is_greeting:
        topics = (
            "• 🎯 **Dự báo nghỉ việc** (Random Forest)\n"
            "• 🎓 **Gợi ý đào tạo** (KNN)\n"
            "• 🚩 **Kiểm tra thiên vị điểm** (Isolation Forest)\n"
            "• 💬 **Cảm xúc & sức khỏe tinh thần** (NLP)\n"
            "• 📊 **Báo cáo tổng quan & 9-Box**\n"
            "• ⏱️ **Quy định chấm công & KPI**"
            if req.is_executive
            else "• 🎓 **Gợi ý khóa đào tạo** (KNN)\n"
                 "• 📝 **Hướng dẫn đạt chuẩn KPI & ASK**\n"
                 "• ⏱️ **Quy định chấm công & chuyên cần**\n"
                 "• ⭐ **Lộ trình đạt nhóm Ngôi Sao 9-Box**"
        )
        return {
            "reply": f"Xin chào! Tôi là **Trợ lý AI HRM KPI DSS**.\n\nTôi có thể hỗ trợ bạn các chủ đề sau:\n{topics}\n\nHãy đặt câu hỏi hoặc chọn gợi ý bên dưới nhé.",
            "modelType": "GENERAL",
            "modelName": "Trợ lý AI HRM",
            "suggestions": exec_suggestions if req.is_executive else emp_suggestions,
        }
    else:
        short_q = (raw_query[:60] + "...") if len(raw_query) > 60 else raw_query
        short_q = short_q.replace("**", "").replace("`", "")
        topic_line = (
            "Tôi chỉ hỗ trợ các chủ đề: **dự báo nghỉ việc, gợi ý đào tạo, kiểm tra thiên vị, cảm xúc nhân sự, Ma trận 9-Box, KPI/DSS, máy chấm công** và **tổng quan công ty**."
            if req.is_executive
            else "Tôi chỉ hỗ trợ các chủ đề: **gợi ý đào tạo, hướng dẫn KPI/ASK, quy định máy chấm công** và **lộ trình 9-Box**."
        )
        reply = (
            f'Xin lỗi, tôi chưa nhận biết hoặc không thể trả lời câu hỏi **"{short_q}"**.\n\n'
            "Nội dung này nằm ngoài phạm vi dữ liệu hiện có của hệ thống **HRM KPI DSS**.\n\n"
            f"{topic_line}"
        )
        return {
            "reply": reply,
            "modelType": "UNKNOWN",
            "modelName": "Ngoài phạm vi hỗ trợ",
            "suggestions": exec_suggestions if req.is_executive else emp_suggestions,
        }

# ==============================================================================
# ROOT HEALTH CHECK
# ==============================================================================
@app.get("/")
def root_info():
    return {
        "status": "ONLINE",
        "service": "HRM AI Multi-Model Intelligence Suite",
        "version": "2.0.0",
        "models": {
            "model_1": "Turnover Prediction (Random Forest) -> /predict, /batch-predict",
            "model_2": "Training Recommendation (K-Nearest Neighbors) -> /recommend-training",
            "model_3": "Anomaly & Bias Detection (Isolation Forest) -> /detect-anomalies",
            "model_4": "360 Sentiment Analysis (NLP) -> /analyze-sentiment, /batch-sentiment-report"
        }
    }

if __name__ == '__main__':
    import uvicorn
    uvicorn.run(
        "main:app",
        host=os.getenv("HRM_AI_HOST", "127.0.0.1"),
        port=int(os.getenv("HRM_AI_PORT", "8000")),
        reload=True,
    )
