
%% 辅助函数: 光伏与EV联合鲁棒优化 (15分钟间隔)
function [E_opt, P_opt, total_cost, x, avg_sell] = pv_robust_optimize15_pen_ev(PV_data, EV_data, params)
    % 参数提取
    C_e = params.C_e;       % 储能容量成本
    C_p = params.C_p;       % 储能功率成本
    L = params.L;           % 储能寿命
    eta_c = params.eta_c;   % 充电效率
    eta_d = params.eta_d;   % 放电效率
    c_curt = params.c_curt; % 弃光惩罚
    c_buy = params.c_buy;   % 购电价格
    c_sell = params.c_sell; % 售电价格
    robust_level = params.robust_level; % 鲁棒水平 (Gamma)
    SOC_min = params.SOC_min; % 最小SOC比例
    SOC_max = params.SOC_max; % 最大SOC比例
    pv_error_std = params.pv_error_std; % 光伏预测误差标准差
    
    % 【新增】提取EV误差参数 (若未定义则默认为0，兼容旧代码)
    if isfield(params, 'ev_error_std')
        ev_error_std = params.ev_error_std;
    else
        ev_error_std = 0; 
    end
    
    % 获取数据维度
    [N_s, T] = size(PV_data); % 场景数, 时间步长
    
    % 检查电价向量长度
    if length(c_buy) ~= T
        error('购电价格向量长度(%d)与时间步长(%d)不匹配', length(c_buy), T);
    end
    
    dt = 0.25; % 时间步长(小时) - 15分钟
    
    % 1. 计算光伏预测误差边界 (Worst case: 实际出力 < 预测值)
    pv_error_bound = robust_level * pv_error_std * abs(PV_data);
    
    % 2. 【新增】计算EV负荷预测误差边界 (Worst case: 实际负荷 > 预测值)
    % 审稿人回应点：将EV负荷的不确定性纳入鲁棒集
    ev_error_bound = robust_level * ev_error_std * abs(EV_data);
    
    % 变量总数: 2 (E_max, P_max) + N_s*T*6 (调度变量)
    nVars = 2 + N_s*T*6;
    
    % 初始化目标函数系数
    f = zeros(nVars, 1);
    f(1) = C_e;            % E_max 系数
    f(2) = C_p;            % P_max 系数
    
    % 定义11:00-13:00时段惩罚 (11:00-13:00对应第45-52个时间点)
    penalty_hours = 45:52; % 11:00-13:00时段
    c_penalty = 0.0;       % 惩罚系数 (元/kWh)
    
    % 运行成本系数 - 乘以时间步长dt
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            f(idx.P_buy) = (L/N_s) * c_buy(t) * dt;
            
            % 对11:00-13:00时段的售电行为添加惩罚
            if ismember(t, penalty_hours)
                f(idx.P_sell) = -(L/N_s) * (c_sell(t) - c_penalty) * dt; % 减少售电收益
            else
                f(idx.P_sell) = -(L/N_s) * c_sell(t) * dt; % 正常售电收益
            end
            
            f(idx.Curt) = (L/N_s) * c_curt * dt;
        end
    end
    
    % 约束预分配
    Aeq = [];
    beq = [];
    Aineq = [];
    bineq = [];
    
    % 1. 鲁棒功率平衡约束 (修改核心)
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            
            % 创建约束行: P_dis + P_buy - P_ch - P_sell - Curt = Load - PV
            Aeq_row = zeros(1, nVars);
            Aeq_row([idx.P_discharge, idx.P_buy, idx.P_charge, idx.P_sell, idx.Curt]) = ...
                [1, 1, -1, -1, -1]; 
            
            % 构造最坏情况 (Worst-Case Scenario)：
            % 1. PV出力极小 (Conservative Supply)
            worst_pv = max(0, PV_data(s,t) - pv_error_bound(s,t)); 
            
            % 2. 【修改】EV负荷极大 (Conservative Demand)
            worst_ev = EV_data(s,t) + ev_error_bound(s,t);
            
            % 平衡方程右侧: 净负荷 = 最大的需求 - 最小的供给
            rhs = worst_ev - worst_pv;
            
            Aeq = [Aeq; sparse(Aeq_row)];
            beq = [beq; rhs];
        end
    end
    
    % 2. SOC动态约束
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            Aeq_row = zeros(1, nVars);
            
            if t == 1
                % 初始状态 = SOC0 * E_max
                Aeq_row([idx.S, idx.P_charge, idx.P_discharge]) = ...
                    [1, -eta_c*dt, (1/eta_d)*dt];
                Aeq_row(1) = -params.SOC0;  % -SOC0 * E_max
                Aeq = [Aeq; sparse(Aeq_row)];
                beq = [beq; 0];
            else
                idx_prev = get_var_idx(s, t-1, T, N_s);
                Aeq_row([idx.S, idx_prev.S, idx.P_charge, idx.P_discharge]) = ...
                    [1, -1, -eta_c*dt, (1/eta_d)*dt];
                Aeq = [Aeq; sparse(Aeq_row)];
                beq = [beq; 0];
            end
        end
        
        % 结束SOC约束
        idxT = get_var_idx(s, T, T, N_s);
        Aeq_row = zeros(1, nVars);
        Aeq_row(idxT.S) = 1;
        Aeq_row(1) = -params.SOC0;  % -SOC0 * E_max
        Aeq = [Aeq; sparse(Aeq_row)];
        beq = [beq; 0];
    end
    
    % 3. 储能容量约束
    for s = 1:N_s
        % 初始时刻约束
        idx0 = get_var_idx(s, 1, T, N_s);
        
        % SOC下限约束: S0 >= SOC_min * E_max
        Aineq_row1 = zeros(1, nVars);
        Aineq_row1(1) = SOC_min; % SOC_min * E_max
        Aineq_row1(idx0.S) = -1; % -S0
        Aineq = [Aineq; sparse(Aineq_row1)];
        bineq = [bineq; 0];
        
        % SOC上限约束: S0 <= SOC_max * E_max
        Aineq_row2 = zeros(1, nVars);
        Aineq_row2(1) = -SOC_max; % -SOC_max * E_max
        Aineq_row2(idx0.S) = 1; % S0
        Aineq = [Aineq; sparse(Aineq_row2)];
        bineq = [bineq; 0];
        
        % 其他时刻约束
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            
            % SOC下限约束: S^{s,t} >= SOC_min * E_max
            Aineq_row1 = zeros(1, nVars);
            Aineq_row1(1) = SOC_min; % SOC_min * E_max
            Aineq_row1(idx.S) = -1; % -S^{s,t}
            Aineq = [Aineq; sparse(Aineq_row1)];
            bineq = [bineq; 0];
            
            % SOC上限约束: S^{s,t} <= SOC_max * E_max
            Aineq_row2 = zeros(1, nVars);
            Aineq_row2(1) = -SOC_max; % -SOC_max * E_max
            Aineq_row2(idx.S) = 1; % S^{s,t}
            Aineq = [Aineq; sparse(Aineq_row2)];
            bineq = [bineq; 0];
        end
    end
    
    % 4. 充放电功率约束
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            
            % P_c^{s,t} <= P_max
            Aineq_row1 = zeros(1, nVars);
            Aineq_row1(idx.P_charge) = 1;
            Aineq_row1(2) = -1; % -P_max
            Aineq = [Aineq; sparse(Aineq_row1)];
            bineq = [bineq; 0];
            
            % P_d^{s,t} <= P_max
            Aineq_row2 = zeros(1, nVars);
            Aineq_row2(idx.P_discharge) = 1;
            Aineq_row2(2) = -1; % -P_max
            Aineq = [Aineq; sparse(Aineq_row2)];
            bineq = [bineq; 0];
        end
    end
    
    % 5. 非负约束
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            
            % 所有调度变量 >= 0
            Aineq_row = zeros(1, nVars);
            Aineq_row([idx.P_charge, idx.P_discharge, idx.P_buy, idx.P_sell, idx.Curt]) = -1;
            Aineq = [Aineq; sparse(Aineq_row)];
            bineq = [bineq; 0];
        end
    end
    
    % 变量边界
    lb = zeros(nVars, 1);     % 所有变量 >= 0
    ub = inf(nVars, 1);       % 无上界
    
    % 求解线性规划
    options = optimoptions('linprog', ...
        'Display', 'off', ...
        'Algorithm', 'dual-simplex', ...
        'MaxIterations', 10000);
    
    [x, fval, exitflag] = linprog(f, Aineq, bineq, Aeq, beq, lb, ub, options);
    
    if exitflag <= 0
        % 尝试使用另一种算法
        options.Algorithm = 'interior-point';
        [x, fval, exitflag] = linprog(f, Aineq, bineq, Aeq, beq, lb, ub, options);
    end
    
    if exitflag <= 0
        E_opt = 0;
        P_opt = 0;
        total_cost = Inf;
        avg_sell = 0; % 优化失败
        return;
    end
    
    % 提取结果
    E_opt = x(1);
    P_opt = x(2);
    total_cost = fval;
    
    % 计算日均卖给电网的电力量
    total_sell_energy = 0;
    for s = 1:N_s
        for t = 1:T
            idx = get_var_idx(s, t, T, N_s);
            total_sell_energy = total_sell_energy + x(idx.P_sell) * dt; % kWh
        end
    end
    avg_sell = total_sell_energy / N_s; % 日均售电量 (kWh/天)
    
    % 辅助函数：获取变量索引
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
end