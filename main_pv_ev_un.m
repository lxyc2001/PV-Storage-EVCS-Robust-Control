
% 主程序 - 增加可靠性/违约风险分析 (含EV不确定性)
clc;
clear;
close all;

%% 参数设置
params = struct();
params.C_e = 600;       % 储能容量成本 (元/kWh)
params.C_p = 500;       % 储能功率成本 (元/kW)
params.L = 365*10;      % 储能寿命 (10年)
params.eta_c = 0.9;     % 充电效率
params.eta_d = 0.9;     % 放电效率
params.c_curt = 0.2;    % 弃光惩罚 (元/kWh)
params.SOC0 = 0.4;      % 初始/结束SOC比例
params.SOC_min = 0.2;   % 最小SOC比例
params.SOC_max = 0.9;   % 最大SOC比例

% 电价设置 (分时电价) - 扩展为15分钟间隔
hourly_buy = zeros(1,24);
hourly_buy(0+1:6) = 0.40;   
hourly_buy(22:24) = 0.40;   
hourly_buy(6+1:8) = 0.65;   
hourly_buy(11+1:13) = 0.65; 
hourly_buy(15+1:18) = 0.65; 
hourly_buy(21+1) = 0.65;    
hourly_buy(8+1:11) = 1.15;  
hourly_buy(13+1:15) = 1.15; 
hourly_buy(18+1:21) = 1.15; 
params.c_buy = repelem(hourly_buy, 4);
params.c_sell = 0.3 * ones(1, 96);

%% 加载数据
load('pv_72days.mat');
pv_15min = zeros(72, 96);
for day = 1:72
    minute_data = pv_72days(:, day);
    reshaped_data = reshape(minute_data, 15, 96);
    pv_15min(day, :) = mean(reshaped_data, 1);
end

load('ev_power60.mat');
ev_15min = ev_power;

%% 鲁棒参数设置 (响应审稿人意见)
% 光伏预测误差标准差 (基于历史数据分析)
params.pv_error_std = 0.55; 

% 【新增】EV负荷不确定性参数
% 审稿人建议：将EV负荷的不确定性纳入考量。
% EV行为通常具有较高随机性，此处设置0.30作为对充电波动的不确定性预算
params.ev_error_std = 0.30; 

%% 鲁棒水平敏感性分析
robust_levels = 0.0:0.2:1.0;
results = struct('level', num2cell(robust_levels), ...
                 'E_opt', [], 'P_opt', [], 'cost', [], 'avg_sell', [], ...
                 'reliability', []);

fprintf('\n===== 鲁棒水平敏感性分析 (15分钟间隔) =====\n');
fprintf('注: 已包含EV负荷不确定性 (Std = %.2f)\n', params.ev_error_std);

for i = 1:length(robust_levels)
    params.robust_level = robust_levels(i);
    [E, P, cost, ~, avg_sell] = pv_robust_optimize15_pen_ev(pv_15min, ev_15min, params);
    results(i).E_opt = E;
    results(i).P_opt = P;
    results(i).cost = cost;
    results(i).avg_sell = avg_sell;
    
    fprintf('鲁棒水平: %.1f, 容量: %.2f kWh, 功率: %.2f kW, 总成本: %.2f 元, 日均售电: %.2f kWh\n', ...
            robust_levels(i), E, P, cost, avg_sell);
end

%% ========== 新增:可靠性评估 ==========
fprintf('\n===== 可靠性/违约风险评估 =====\n');
n_monte_carlo = 50; % 每个场景的蒙特卡洛模拟次数

for i = 1:length(robust_levels)
    fprintf('\n评估鲁棒水平 %.1f 的配置...\n', robust_levels(i));
    
    % 对该鲁棒水平下的储能配置进行可靠性评估
    reliability_metrics = reliability_evaluation(...
        results(i).E_opt, results(i).P_opt, ...
        pv_15min, ev_15min, params, n_monte_carlo);
    
    % 保存可靠性指标
    results(i).reliability = reliability_metrics;
    
    % 显示详细结果
    fprintf('  可靠性: %.2f%%\n', reliability_metrics.reliability);
    fprintf('  违约率: %.2f%%\n', reliability_metrics.violation_rate);
    fprintf('  负荷削减率: %.2f%%\n', reliability_metrics.load_shedding_rate);
    fprintf('  平均削减负荷: %.4f kWh/天\n', reliability_metrics.avg_load_shed);
    fprintf('  严重违约率: %.2f%%\n', reliability_metrics.severe_violation_rate);
end

%% 计算日均运行成本
daily_costs = zeros(size(robust_levels));
for i = 1:length(robust_levels)
    capital_cost = params.C_e * results(i).E_opt + params.C_p * results(i).P_opt;
    daily_costs(i) = (results(i).cost - capital_cost) / (params.L / 365);
end

%% ========== 绘制结果(增强版) ==========
figure('Name', '鲁棒优化敏感性分析');
set(gcf, 'Position', [100, 100, 1400, 900]);

% 提取可靠性数据
reliability_data = [results.reliability];
violation_rates = [reliability_data.violation_rate];
load_shedding_rates = [reliability_data.load_shedding_rate];
avg_load_shed = [reliability_data.avg_load_shed];

% 1. 储能容量 vs 鲁棒水平
subplot(3, 3, 1);
bar(robust_levels, [results.E_opt], 'FaceColor', [0.2, 0.4, 0.8]);
title('储能容量 vs 鲁棒水平');
xlabel('鲁棒水平');
ylabel('容量 (kWh)');
grid on;

% 2. 储能功率 vs 鲁棒水平
subplot(3, 3, 2);
bar(robust_levels, [results.P_opt], 'FaceColor', [0.4, 0.8, 0.2]);
title('储能功率 vs 鲁棒水平');
xlabel('鲁棒水平');
ylabel('功率 (kW)');
grid on;

% 3. 日均运行成本 vs 鲁棒水平
subplot(3, 3, 3);
bar(robust_levels, daily_costs, 'FaceColor', [0.8, 0.4, 0.2]);
title('日均运行成本 vs 鲁棒水平');
xlabel('鲁棒水平');
ylabel('成本 (元/天)');
grid on;

% 4. 日均售电量 vs 鲁棒水平
subplot(3, 3, 4);
bar(robust_levels, [results.avg_sell], 'FaceColor', [0.6, 0.2, 0.8]);
title('日均售电量 vs 鲁棒水平');
xlabel('鲁棒水平');
ylabel('售电量 (kWh/天)');
grid on;

% 5. 【新增】可靠性 vs 鲁棒水平
subplot(3, 3, 5);
hold on;
yyaxis left
bar(robust_levels, [reliability_data.reliability], 'FaceColor', [0.2, 0.8, 0.4]);
ylabel('可靠性 (%)');
ylim([min([reliability_data.reliability])-5, 101]);

yyaxis right
plot(robust_levels, violation_rates, 'r-o', 'LineWidth', 2, 'MarkerSize', 8);
ylabel('违约率 (%)');
ylim([0, max(violation_rates)*1.2]);

title('可靠性与违约率 vs 鲁棒水平');
xlabel('鲁棒水平');
legend('可靠性', '违约率', 'Location', 'best');
grid on;

% 6. 【新增】负荷削减风险 vs 鲁棒水平
subplot(3, 3, 6);
yyaxis left
bar(robust_levels, load_shedding_rates, 'FaceColor', [0.9, 0.3, 0.3]);
ylabel('削负荷事件概率 (%)');

yyaxis right
plot(robust_levels, avg_load_shed, 'b-s', 'LineWidth', 2, 'MarkerSize', 8);
ylabel('平均削减负荷 (kWh/天)');

title('负荷削减风险 vs 鲁棒水平');
xlabel('鲁棒水平');
legend('削负荷率', '平均削减量', 'Location', 'best');
grid on;

% 7. 【新增】成本-可靠性权衡分析
subplot(3, 3, 7);
scatter(daily_costs, [reliability_data.reliability], 100, robust_levels, 'filled');
colorbar;
xlabel('日均运行成本 (元/天)');
ylabel('可靠性 (%)');
title('成本-可靠性权衡(颜色=鲁棒水平)');
grid on;
% 添加标注
for i = 1:length(robust_levels)
    text(daily_costs(i), [reliability_data(i).reliability], ...
         sprintf('%.1f', robust_levels(i)), 'FontSize', 8);
end

% 8. 【新增】总成本vs违约成本对比
subplot(3, 3, 8);
% 估算违约成本(基于负荷削减)
violation_cost_factor = 10; % 削负荷惩罚系数(元/kWh)
estimated_violation_cost = avg_load_shed * violation_cost_factor * 365 / params.L;

hold on;
b = bar(robust_levels, [daily_costs; estimated_violation_cost]', 'grouped');
b(1).FaceColor = [0.3, 0.5, 0.8];
b(2).FaceColor = [0.9, 0.3, 0.3];
ylabel('成本 (元/天)');
xlabel('鲁棒水平');
title('运行成本 vs 违约成本');
legend('日均运行成本', '预期违约成本', 'Location', 'best');
grid on;

% 9. 【新增】综合评价指标
subplot(3, 3, 9);
% 计算综合得分(归一化)
normalized_cost = (daily_costs - min(daily_costs)) / (max(daily_costs) - min(daily_costs));
normalized_reliability = ([reliability_data.reliability] - min([reliability_data.reliability])) / ...
                        (max([reliability_data.reliability]) - min([reliability_data.reliability]));
comprehensive_score = 100 * (0.5 * (1 - normalized_cost) + 0.5 * normalized_reliability);

bar(robust_levels, comprehensive_score, 'FaceColor', [0.5, 0.3, 0.7]);
ylabel('综合得分');
xlabel('鲁棒水平');
title('综合评价 (成本50% + 可靠性50%)');
grid on;
% 标注最优点
[max_score, best_idx] = max(comprehensive_score);
hold on;
plot(robust_levels(best_idx), max_score, 'r*', 'MarkerSize', 15, 'LineWidth', 2);
text(robust_levels(best_idx), max_score-5, ...
     sprintf('最优: %.1f', robust_levels(best_idx)), ...
     'HorizontalAlignment', 'center', 'FontWeight', 'bold');

sgtitle('鲁棒优化敏感性分析(含可靠性评估)', 'FontSize', 16, 'FontWeight', 'bold');

%% 输出关键对比表格
fprintf('\n\n===== 鲁棒优化效果对比表 =====\n');
fprintf('%-10s %-12s %-12s %-12s %-15s %-15s %-15s\n', ...
        '鲁棒水平', '储能容量', '储能功率', '日均成本', '可靠性', '违约率', '削负荷率');
fprintf('%-10s %-12s %-12s %-12s %-15s %-15s %-15s\n', ...
        '', '(kWh)', '(kW)', '(元/天)', '(%)', '(%)', '(%)');
fprintf(repmat('-', 1, 100));
fprintf('\n');

for i = 1:length(robust_levels)
    fprintf('%-10.1f %-12.2f %-12.2f %-12.2f %-15.2f %-15.2f %-15.2f\n', ...
            robust_levels(i), ...
            results(i).E_opt, ...
            results(i).P_opt, ...
            daily_costs(i), ...
            results(i).reliability.reliability, ...
            results(i).reliability.violation_rate, ...
            results(i).reliability.load_shedding_rate);
end

% 计算关键改进指标
fprintf('\n===== 鲁棒优化价值分析 =====\n');
non_robust_idx = 1; % 鲁棒水平=0.0
robust_idx = length(robust_levels); % 最高鲁棒水平

reliability_improvement = results(robust_idx).reliability.reliability - ...
                         results(non_robust_idx).reliability.reliability;
violation_reduction = results(non_robust_idx).reliability.violation_rate - ...
                     results(robust_idx).reliability.violation_rate;
cost_increase = daily_costs(robust_idx) - daily_costs(non_robust_idx);
cost_increase_pct = cost_increase / daily_costs(non_robust_idx) * 100;

fprintf('从鲁棒水平 %.1f 提升到 %.1f:\n', robust_levels(non_robust_idx), robust_levels(robust_idx));
fprintf('  可靠性提升: %.2f 百分点 (%.2f%% → %.2f%%)\n', ...
        reliability_improvement, ...
        results(non_robust_idx).reliability.reliability, ...
        results(robust_idx).reliability.reliability);
fprintf('  违约率降低: %.2f 百分点 (%.2f%% → %.2f%%)\n', ...
        violation_reduction, ...
        results(non_robust_idx).reliability.violation_rate, ...
        results(robust_idx).reliability.violation_rate);
fprintf('  日均成本增加: %.2f 元/天 (增幅 %.1f%%)\n', ...
        cost_increase, cost_increase_pct);

%% 详细调度结果分析
target_day = 23;
target_level = 0.2;

idx = find(abs([results.level] - target_level) < 1e-5);
if ~isempty(idx)
    params.robust_level = target_level;
    [E_opt, P_opt, total_cost, x, avg_sell] = pv_robust_optimize15_pen(pv_15min, ev_15min, params);
    
    T = 96;
    N_s = size(pv_15min, 1);
    
    P_charge = zeros(T,1);
    P_discharge = zeros(T,1);
    P_buy = zeros(T,1);
    P_sell = zeros(T,1);
    Curt = zeros(T,1);
    S = zeros(T,1);
    
    for t = 1:T
        idx_var = get_var_idx(target_day, t, T, N_s);
        P_charge(t) = x(idx_var.P_charge);
        P_discharge(t) = x(idx_var.P_discharge);
        P_buy(t) = x(idx_var.P_buy);
        P_sell(t) = x(idx_var.P_sell);
        Curt(t) = x(idx_var.Curt);
        S(t) = x(idx_var.S);
    end
    
    daily_sell_energy = sum(P_sell) * 0.25;
    actual_pv = pv_15min(target_day, :)';
    actual_ev = ev_15min(target_day, :)';
    
    % 计算鲁棒边界用于绘图
    conservative_pv = max(0, actual_pv - target_level * params.pv_error_std * abs(actual_pv));
    conservative_ev = actual_ev + target_level * params.ev_error_std * abs(actual_ev); % 绘制EV上限
    
    excess_pv = max(0, actual_pv - conservative_pv - Curt);
    
    % 绘制调度结果
    figure('Position', [100, 100, 1200, 1000], 'Name', '详细调度结果')
    hours = (0.25:0.25:24)';
    
    subplot(4,1,1)
    hold on
    plot(hours, actual_pv, 'LineWidth', 2, 'Color', [0.9 0.6 0.2], 'DisplayName','实际光伏')
    plot(hours, conservative_pv, '--', 'LineWidth', 1.5, 'Color', [0.7 0.4 0.1], 'DisplayName','保守光伏预测')
    plot(hours, actual_ev, 'LineWidth', 2, 'Color', [0.2 0.6 0.9], 'DisplayName','实际EV负荷')
    plot(hours, conservative_ev, ':', 'LineWidth', 1.5, 'Color', [0.1 0.3 0.6], 'DisplayName','保守EV预测(上限)')
    title('光伏出力与电动车负荷 (含不确定性边界)')
    ylabel('功率 (kW)')
    legend('Location','best')
    grid on
    xlim([0 24])
    xticks(0:4:24)
    xlabel('时间 (小时)')
    
    subplot(4,1,2)
    yyaxis left
    hold on
    bar(hours, P_discharge, 0.8, 'FaceColor', [0.8 0.2 0.2], 'EdgeColor','none', 'DisplayName','放电')
    bar(hours, -P_charge, 0.8, 'FaceColor', [0.2 0.8 0.2], 'EdgeColor','none', 'DisplayName','充电')
    bar(hours, P_sell, 0.8, 'FaceColor', [0.1 0.6 0.3], 'EdgeColor','none', 'DisplayName','售电')
    ylabel('充放电功率 (kW)')
    
    yyaxis right
    plot(hours, S, 'k-', 'LineWidth', 2, 'DisplayName','SOC')
    ylabel('储能SOC (kWh)')
    title('储能调度')
    legend('Location','best')
    grid on
    xlim([0 24])
    xticks(0:4:24)
    
    subplot(4,1,3)
    hold on
    bar(hours, P_buy, 0.8, 'FaceColor', [0.8 0.4 0.1], 'EdgeColor','none', 'DisplayName','购电')
    bar(hours, -P_sell, 0.8, 'FaceColor', [0.1 0.6 0.3], 'EdgeColor','none', 'DisplayName','售电')
    fill([11, 11, 13, 13], [max(P_buy)*1.1, min(-P_sell)*1.1, min(-P_sell)*1.1, max(P_buy)*1.1], ...
         [1 0.8 0.8], 'FaceAlpha', 0.3, 'EdgeColor', 'none', 'DisplayName', '售电惩罚时段')
    title(sprintf('电网交互 (日售电量: %.2f kWh)', daily_sell_energy))
    ylabel('功率 (kW)')
    legend('Location','best')
    grid on
    xlim([0 24])
    xticks(0:4:24)
    xlabel('时间 (小时)')
    
    subplot(4,1,4)
    hold on
    area(hours, conservative_pv, 'FaceColor', [0.9 0.7 0.3], 'EdgeColor','none', 'DisplayName','已利用光伏')
    area(hours, excess_pv, 'FaceColor', [0.7 0.3 0.7], 'EdgeColor','none', 'DisplayName','可用但未利用光伏')
    area(hours, Curt, 'FaceColor', [0.5 0.2 0.5], 'EdgeColor','none', 'DisplayName','弃光')
    plot(hours, actual_pv, 'k-', 'LineWidth', 1.5, 'DisplayName','总光伏')
    title('光伏利用情况')
    ylabel('功率 (kW)')
    legend('Location','best')
    grid on
    xlim([0 24])
    xticks(0:4:24)
    xlabel('时间 (小时)')
    
    set(gcf, 'Color', 'w')
    sgtitle(sprintf('第%d天调度结果 (鲁棒水平=%.1f, 储能容量=%.2f kWh, 储能功率=%.2f kW)', ...
                    target_day, target_level, E_opt, P_opt), 'FontSize', 16)
end

% 辅助函数
function idx = get_var_idx(s, t, T, N_s)
    base = 2 + (s-1)*T*6;
    offset = (t-1)*6;
    idx = struct(...
        'P_charge', base + offset + 1,...
        'P_discharge', base + offset + 2,...
        'P_buy', base + offset + 3,...
        'P_sell', base + offset + 4,...
        'Curt', base + offset + 5,...
        'S', base + offset + 6);
end

%% ========== 场景压力测试对比:确定性 vs 鲁棒优化 ==========
fprintf('\n\n========================================\n');
fprintf('===== 场景压力测试:确定性 vs 鲁棒优化 =====\n');
fprintf('========================================\n');

% 选择要对比的配置
deterministic_idx = find(abs(robust_levels - 0.0) < 1e-5);  % α=0.0
robust_idx = find(abs(robust_levels - 1.0) < 1e-5);         % α=1.0

if isempty(deterministic_idx) || isempty(robust_idx)
    warning('未找到α=0.0或α=1.0的配置,跳过压力测试');
else
    % 测试场景数
    N_s = size(pv_15min, 1);
    n_test_scenarios = min(N_s, 30);  % 使用30个场景进行测试
    
    %% 测试确定性优化配置(α=0)
    fprintf('\n----- 测试配置1: 确定性优化 (α=%.1f) -----\n', robust_levels(deterministic_idx));
    fprintf('储能容量: %.2f kWh, 储能功率: %.2f kW\n', ...
            results(deterministic_idx).E_opt, results(deterministic_idx).P_opt);
    
    % 设置参数
    params.robust_level = robust_levels(deterministic_idx);
    
    % 在真实场景下测试
    fprintf('\n测试场景: 真实场景(随机误差)\n');
    det_actual = scenario_stress_test(...
        results(deterministic_idx).E_opt, ...
        results(deterministic_idx).P_opt, ...
        pv_15min, ev_15min, params, 'actual', n_test_scenarios);
    
    % 在最差场景下测试
    fprintf('\n测试场景: 最差场景(最大负偏差)\n');
    det_worst = scenario_stress_test(...
        results(deterministic_idx).E_opt, ...
        results(deterministic_idx).P_opt, ...
        pv_15min, ev_15min, params, 'worst', n_test_scenarios);
    
    %% 测试鲁棒优化配置(α=1.0)
    fprintf('\n\n----- 测试配置2: 鲁棒优化 (α=%.1f) -----\n', robust_levels(robust_idx));
    fprintf('储能容量: %.2f kWh, 储能功率: %.2f kW\n', ...
            results(robust_idx).E_opt, results(robust_idx).P_opt);
    
    % 设置参数
    params.robust_level = robust_levels(robust_idx);
    
    % 在真实场景下测试
    fprintf('\n测试场景: 真实场景(随机误差)\n');
    robust_actual = scenario_stress_test(...
        results(robust_idx).E_opt, ...
        results(robust_idx).P_opt, ...
        pv_15min, ev_15min, params, 'actual', n_test_scenarios);
    
    % 在最差场景下测试
    fprintf('\n测试场景: 最差场景(最大负偏差)\n');
    robust_worst = scenario_stress_test(...
        results(robust_idx).E_opt, ...
        results(robust_idx).P_opt, ...
        pv_15min, ev_15min, params, 'worst', n_test_scenarios);
    
    %% ========== 对比报告 ==========
    fprintf('\n\n========================================\n');
    fprintf('===== 压力测试对比报告 =====\n');
    fprintf('========================================\n');
    
    fprintf('\n【真实场景对比】\n');
    fprintf('%-30s %-20s %-20s %-20s\n', '指标', '确定性优化(α=0)', '鲁棒优化(α=1.0)', '改善');
    fprintf(repmat('-', 1, 90)); fprintf('\n');
    
    fprintf('%-30s %-20d %-20d %-20d\n', 'SOC过充事件', ...
            det_actual.soc_overflow_events, robust_actual.soc_overflow_events, ...
            det_actual.soc_overflow_events - robust_actual.soc_overflow_events);
    fprintf('%-30s %-20d %-20d %-20d\n', 'SOC过放事件', ...
            det_actual.soc_underflow_events, robust_actual.soc_underflow_events, ...
            det_actual.soc_underflow_events - robust_actual.soc_underflow_events);
    fprintf('%-30s %-20d %-20d %-20d\n', '紧急购电事件', ...
            det_actual.emergency_purchase_events, robust_actual.emergency_purchase_events, ...
            det_actual.emergency_purchase_events - robust_actual.emergency_purchase_events);
    fprintf('%-30s %-20.2f %-20.2f %-20.2f\n', '紧急购电总量(kWh)', ...
            det_actual.total_emergency_power, robust_actual.total_emergency_power, ...
            det_actual.total_emergency_power - robust_actual.total_emergency_power);
    
    fprintf('\n【最差场景对比】\n');
    fprintf('%-30s %-20s %-20s %-20s\n', '指标', '确定性优化(α=0)', '鲁棒优化(α=1.0)', '改善');
    fprintf(repmat('-', 1, 90)); fprintf('\n');
    
    fprintf('%-30s %-20d %-20d %-20d\n', 'SOC过充事件', ...
            det_worst.soc_overflow_events, robust_worst.soc_overflow_events, ...
            det_worst.soc_overflow_events - robust_worst.soc_overflow_events);
    fprintf('%-30s %-20d %-20d %-20d\n', 'SOC过放事件', ...
            det_worst.soc_underflow_events, robust_worst.soc_underflow_events, ...
            det_worst.soc_underflow_events - robust_worst.soc_underflow_events);
    fprintf('%-30s %-20d %-20d %-20d\n', '紧急购电事件', ...
            det_worst.emergency_purchase_events, robust_worst.emergency_purchase_events, ...
            det_worst.emergency_purchase_events - robust_worst.emergency_purchase_events);
    fprintf('%-30s %-20.2f %-20.2f %-20.2f\n', '紧急购电总量(kWh)', ...
            det_worst.total_emergency_power, robust_worst.total_emergency_power, ...
            det_worst.total_emergency_power - robust_worst.total_emergency_power);
    
    %% 计算风险价值
    fprintf('\n【鲁棒优化价值分析】\n');
    
    % 成本增加
    cost_increase_total = results(robust_idx).cost - results(deterministic_idx).cost;
    cost_increase_daily = (daily_costs(robust_idx) - daily_costs(deterministic_idx));
    
    % 避免的故障次数
    failures_avoided_actual = (det_actual.soc_overflow_events + det_actual.soc_underflow_events + ...
                               det_actual.emergency_purchase_events) - ...
                              (robust_actual.soc_overflow_events + robust_actual.soc_underflow_events + ...
                               robust_actual.emergency_purchase_events);
    
    failures_avoided_worst = (det_worst.soc_overflow_events + det_worst.soc_underflow_events + ...
                              det_worst.emergency_purchase_events) - ...
                             (robust_worst.soc_overflow_events + robust_worst.soc_underflow_events + ...
                              robust_worst.emergency_purchase_events);
    
    % 估算每次故障的成本(设备损坏、停电损失等)
    failure_cost = 50;  % 元/次
    
    fprintf('成本增加: %.2f元/天 (总计%.2f元)\n', cost_increase_daily, cost_increase_total);
    fprintf('\n真实场景下:\n');
    fprintf('  避免故障次数: %d次\n', failures_avoided_actual);
    fprintf('  估算价值: %.2f元 (%.2f元/天)\n', ...
            failures_avoided_actual * failure_cost, ...
            failures_avoided_actual * failure_cost / n_test_scenarios);
    
    fprintf('\n最差场景下:\n');
    fprintf('  避免故障次数: %d次\n', failures_avoided_worst);
    fprintf('  估算价值: %.2f元 (%.2f元/天)\n', ...
            failures_avoided_worst * failure_cost, ...
            failures_avoided_worst * failure_cost / n_test_scenarios);
    
    %% ========== 可视化对比 ==========
    figure('Name', '压力测试对比', 'Position', [100, 100, 1400, 900]);
    
    % 1. 越限事件对比 - 真实场景
    subplot(2, 3, 1);
    categories = {'SOC过充', 'SOC过放', '紧急购电'};
    det_data_actual = [det_actual.soc_overflow_events, det_actual.soc_underflow_events, det_actual.emergency_purchase_events];
    robust_data_actual = [robust_actual.soc_overflow_events, robust_actual.soc_underflow_events, robust_actual.emergency_purchase_events];
    
    x = 1:3;
    width = 0.35;
    b1 = bar(x - width/2, det_data_actual, width, 'FaceColor', [0.8, 0.3, 0.3]);
    hold on;
    b2 = bar(x + width/2, robust_data_actual, width, 'FaceColor', [0.3, 0.8, 0.3]);
    
    set(gca, 'XTick', x, 'XTickLabel', categories);
    ylabel('事件次数');
    title('越限事件对比 - 真实场景');
    legend('确定性(α=0)', '鲁棒(α=1.0)', 'Location', 'best');
    grid on;
    
    % 添加数值标签
    for i = 1:length(x)
        text(x(i) - width/2, det_data_actual(i), num2str(det_data_actual(i)), ...
             'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
        text(x(i) + width/2, robust_data_actual(i), num2str(robust_data_actual(i)), ...
             'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
    end
    
    % 2. 越限事件对比 - 最差场景
    subplot(2, 3, 2);
    det_data_worst = [det_worst.soc_overflow_events, det_worst.soc_underflow_events, det_worst.emergency_purchase_events];
    robust_data_worst = [robust_worst.soc_overflow_events, robust_worst.soc_underflow_events, robust_worst.emergency_purchase_events];
    
    b1 = bar(x - width/2, det_data_worst, width, 'FaceColor', [0.9, 0.4, 0.4]);
    hold on;
    b2 = bar(x + width/2, robust_data_worst, width, 'FaceColor', [0.4, 0.9, 0.4]);
    
    set(gca, 'XTick', x, 'XTickLabel', categories);
    ylabel('事件次数');
    title('越限事件对比 - 最差场景');
    legend('确定性(α=0)', '鲁棒(α=1.0)', 'Location', 'best');
    grid on;
    
    % 添加数值标签
    for i = 1:length(x)
        text(x(i) - width/2, det_data_worst(i), num2str(det_data_worst(i)), ...
             'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
        text(x(i) + width/2, robust_data_worst(i), num2str(robust_data_worst(i)), ...
             'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
    end
    
    % 3. 紧急购电量对比
    subplot(2, 3, 3);
    emergency_power_data = [det_actual.total_emergency_power, robust_actual.total_emergency_power; ...
                            det_worst.total_emergency_power, robust_worst.total_emergency_power];
    
    b = bar(emergency_power_data, 'grouped');
    b(1).FaceColor = [0.8, 0.3, 0.3];
    b(2).FaceColor = [0.3, 0.8, 0.3];
    
    set(gca, 'XTickLabel', {'真实场景', '最差场景'});
    ylabel('紧急购电量 (kWh)');
    title('紧急购电量对比');
    legend('确定性(α=0)', '鲁棒(α=1.0)', 'Location', 'best');
    grid on;
    
    % 4. 改善比例
    subplot(2, 3, 4);
    improvement_actual = (det_data_actual - robust_data_actual) ./ (det_data_actual + 1) * 100;
    improvement_worst = (det_data_worst - robust_data_worst) ./ (det_data_worst + 1) * 100;
    
    b1 = bar(x - width/2, improvement_actual, width, 'FaceColor', [0.2, 0.6, 0.8]);
    hold on;
    b2 = bar(x + width/2, improvement_worst, width, 'FaceColor', [0.6, 0.2, 0.8]);
    
    set(gca, 'XTick', x, 'XTickLabel', categories);
    ylabel('改善比例 (%)');
    title('鲁棒优化改善效果');
    legend('真实场景', '最差场景', 'Location', 'best');
    grid on;
    yline(0, 'k--', 'LineWidth', 1);
    
    % 5. 示例:典型日SOC轨迹对比(最差场景)
    subplot(2, 3, 5);
    example_day = 1;
    det_soc = det_worst.scenario_records{example_day}.SOC_trace;
    robust_soc = robust_worst.scenario_records{example_day}.SOC_trace;
    
    hours = (0.25:0.25:24)';
    plot(hours, det_soc, 'r-', 'LineWidth', 2, 'DisplayName', '确定性(α=0)');
    hold on;
    plot(hours, robust_soc, 'g-', 'LineWidth', 2, 'DisplayName', '鲁棒(α=1.0)');
    
    % 添加 SOC限制线
    yline(params.SOC_min * det_worst.E_max, 'k--', 'SOC_{min}', 'LineWidth', 1.5);
    yline(params.SOC_max * det_worst.E_max, 'k--', 'SOC_{max}', 'LineWidth', 1.5);
    
    % 标记越限点
    underflow_idx = find(det_worst.scenario_records{example_day}.soc_underflow > 0);
    if ~isempty(underflow_idx)
        plot(hours(underflow_idx), det_soc(underflow_idx), 'rx', 'MarkerSize', 10, 'LineWidth', 2);
    end
    
    xlabel('时间 (小时)');
    ylabel('SOC (kWh)');
    title(sprintf('SOC轨迹对比 - 最差场景第%d天', example_day));
    legend('Location', 'best');
    grid on;
    xlim([0 24]);
    
    % 6. 成本-风险权衡
    subplot(2, 3, 6);
    configs = {'确定性\n(α=0)', '鲁棒\n(α=1.0)'};
    daily_costs_compare = [daily_costs(deterministic_idx), daily_costs(robust_idx)];
    total_failures_actual = [sum(det_data_actual), sum(robust_data_actual)];
    total_failures_worst = [sum(det_data_worst), sum(robust_data_worst)];
    
    yyaxis left
    b = bar([1, 2], daily_costs_compare, 'FaceColor', [0.3, 0.5, 0.8]);
    ylabel('日均运行成本 (元/天)');
    
    yyaxis right
    hold on;
    plot([1, 2], total_failures_actual, 'ro-', 'LineWidth', 2, 'MarkerSize', 10, 'DisplayName', '真实场景故障');
    plot([1, 2], total_failures_worst, 'bs-', 'LineWidth', 2, 'MarkerSize', 10, 'DisplayName', '最差场景故障');
    ylabel('总故障次数');
    
    set(gca, 'XTick', [1, 2], 'XTickLabel', configs);
    title('成本-风险权衡');
    legend('Location', 'best');
    grid on;
    
    sgtitle('场景压力测试:确定性优化 vs 鲁棒优化', 'FontSize', 16, 'FontWeight', 'bold');
end



%% ========== 新增分析模块: EV需求不确定性对配置与性能的影响 ==========
fprintf('\n\n==================================================\n');
fprintf('===== 敏感性分析: EV充电需求不确定性 (EV Uncertainty) =====\n');
fprintf('==================================================\n');

% 1. 设定分析参数
% 保持鲁棒水平固定，仅改变EV不确定性程度
fixed_robust_level = 0.2; 
ev_std_range = 0.0:0.1:0.6; % 分析范围: 0% 到 60% 的波动

% 初始化存储结构
ev_sensitivity = struct('std', num2cell(ev_std_range), ...
                        'E_opt', [], 'P_opt', [], ...
                        'cost', [], 'reliability', []);

% 备份原始参数
original_params = params;
params.robust_level = fixed_robust_level; % 固定鲁棒水平

fprintf('分析设定: 固定鲁棒水平 (Gamma) = %.1f\n', fixed_robust_level);
fprintf('%-10s %-12s %-12s %-15s %-15s\n', 'EV Std', '容量(kWh)', '功率(kW)', '日均成本(元)', '可靠性(%)');
fprintf(repmat('-', 1, 70)); fprintf('\n');

% 2. 循环计算
for i = 1:length(ev_std_range)
    % 设置当前的EV不确定性
    params.ev_error_std = ev_std_range(i);
    
    % 执行优化
    [E, P, cost, ~, ~] = pv_robust_optimize15_pen_ev(pv_15min, ev_15min, params);
    
    % 执行可靠性评估 (使用之前定义的 n_monte_carlo)
    rel = reliability_evaluation(E, P, pv_15min, ev_15min, params, 30); % 30次MC模拟以节省时间
    
    % 存储结果
    ev_sensitivity(i).E_opt = E;
    ev_sensitivity(i).P_opt = P;
    
    % 计算日均总成本 (投资 + 运行)
    capital_daily = (params.C_e * E + params.C_p * P) / (params.L / 365);
    run_daily = (cost - (params.C_e * E + params.C_p * P)) / (params.L / 365);
    ev_sensitivity(i).cost = capital_daily + run_daily;
    
    ev_sensitivity(i).reliability = rel.reliability;
    
    % 打印过程数据
    fprintf('%-10.2f %-12.2f %-12.2f %-15.2f %-15.2f\n', ...
            ev_std_range(i), E, P, ev_sensitivity(i).cost, rel.reliability);
end

% 恢复原始参数
params = original_params;

%% 3. 绘制分析图表
figure('Name', 'EV不确定性影响分析', 'Position', [100, 100, 1200, 450]);

% 子图1: 对电池选型的影响 (Sizing)
subplot(1, 3, 1);
yyaxis left
b = bar(ev_std_range, [ev_sensitivity.E_opt], 'FaceColor', [0.2, 0.6, 0.8]);
ylabel('储能容量 (kWh)', 'FontSize', 10, 'FontWeight', 'bold');
ylim([0, max([ev_sensitivity.E_opt])*1.2]);

yyaxis right
p = plot(ev_std_range, [ev_sensitivity.P_opt], 'r-o', 'LineWidth', 2, 'MarkerSize', 6);
ylabel('储能功率 (kW)', 'FontSize', 10, 'FontWeight', 'bold');
ylim([0, max([ev_sensitivity.P_opt])*1.2]);

xlabel('EV需求不确定性 (Std)', 'FontSize', 10, 'FontWeight', 'bold');
title('Battery Sizing vs. EV Uncertainty');
legend([b, p], {'Capacity (kWh)', 'Power (kW)'}, 'Location', 'northwest');
grid on;

% 子图2: 对经济性的影响 (System Performance - Cost)
subplot(1, 3, 2);
costs = [ev_sensitivity.cost];
plot(ev_std_range, costs, 'k-s', 'LineWidth', 2, 'MarkerFaceColor', [0.9, 0.7, 0.3], 'MarkerSize', 8);
xlabel('EV需求不确定性 (Std)', 'FontSize', 10, 'FontWeight', 'bold');
ylabel('日均总成本 (元/天)', 'FontSize', 10, 'FontWeight', 'bold');
title('System Cost vs. EV Uncertainty');
grid on;
% 添加增长率标注
text(ev_std_range(end), costs(end), sprintf('+%.1f%%', (costs(end)-costs(1))/costs(1)*100), ...
     'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'right', 'Color', 'r', 'FontWeight', 'bold');

% 子图3: 对可靠性的影响 (System Performance - Reliability)
subplot(1, 3, 3);
rels = [ev_sensitivity.reliability];
area(ev_std_range, rels, 'FaceColor', [0.7, 0.9, 0.7], 'EdgeColor', [0.3, 0.6, 0.3], 'LineWidth', 1.5);
xlabel('EV需求不确定性 (Std)', 'FontSize', 10, 'FontWeight', 'bold');
ylabel('系统可靠性 (%)', 'FontSize', 10, 'FontWeight', 'bold');
ylim([min(rels)-5, 102]);
title('Reliability vs. EV Uncertainty');
grid on;

% 添加解释性文本
text(mean(ev_std_range), min(rels), 'Higher uncertainty requires larger battery to maintain reliability', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'BackgroundColor', 'w', 'EdgeColor', 'k');

sgtitle('Impact of EV Demand Uncertainty on System Design & Performance', 'FontSize', 14, 'FontWeight', 'bold');