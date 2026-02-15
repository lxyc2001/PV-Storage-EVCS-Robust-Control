

clear all
load('pv_72days.mat'); % 1440×55矩阵 (每分钟数据)

% 初始化15分钟间隔矩阵
pv_15min = zeros(72, 96); % 55天×96个15分钟间隔

% 处理光伏数据 - 转换为15分钟平均值
for day = 1:72
    % 将分钟数据转换为15分钟区块
    minute_data = pv_72days(:, day);
    reshaped_data = reshape(minute_data, 15, 96); % 15分钟×96区块
    pv_15min(day, :) = mean(reshaped_data, 1);   % 计算每15分钟平均值
end
%% GRU光伏预测模型 (提前一小时预测)
% 参数设置
lookback = 24*4;  % 使用过去24小时数据（96个15分钟点）
horizon = 4;      % 提前一小时预测（4个15分钟点）
numFeatures = 1;  % 单变量时间序列
numHiddenUnits = 100; % GRU隐藏单元数

% 准备数据（与LSTM相同）
pv_sequence = pv_15min'; 
pv_sequence = pv_sequence(:);
[pv_normalized, pv_ps] = mapminmax(pv_sequence', 0, 1);
pv_normalized = pv_normalized';

X = {};
Y = [];
for i = 1:(length(pv_normalized) - lookback - horizon + 1)
    X{end+1} = pv_normalized(i:i+lookback-1)';
    Y(end+1) = pv_normalized(i+lookback+horizon-1);
end

% 划分训练测试集
train_ratio = 0.8;
numTrain = floor(length(X) * train_ratio);
XTrain = X(1:numTrain);
YTrain = Y(1:numTrain);
XTest = X(numTrain+1:end);
YTest = Y(numTrain+1:end);

% 转换为MATLAB需要的格式
XTrain = XTrain';
YTrain = YTrain';
XTest = XTest';
YTest = YTest';

% GRU网络结构
layers = [ ...
    sequenceInputLayer(numFeatures)  % 输入[1×96]序列
    gruLayer(numHiddenUnits, 'OutputMode', 'last') % GRU层替换LSTM
    fullyConnectedLayer(50)
    reluLayer()
    fullyConnectedLayer(1)
    regressionLayer()];

% 训练选项（与LSTM相同）
options = trainingOptions('adam', ...
    'MaxEpochs', 30, ...
    'MiniBatchSize', 64, ...
    'InitialLearnRate', 0.001, ...
    'LearnRateSchedule','piecewise', ...
    'LearnRateDropFactor',0.7, ...
    'LearnRateDropPeriod',10, ...
    'Shuffle','every-epoch', ...
    'Verbose',1, ...
    'Plots','training-progress');

% 训练模型
fprintf('训练GRU模型...\n');
net = trainNetwork(XTrain, YTrain, layers, options);

% 预测及后续评估（与LSTM相同）
YPred = predict(net, XTest, 'MiniBatchSize',64);
YTest_denorm = mapminmax('reverse', YTest, pv_ps);
YPred_denorm = mapminmax('reverse', YPred, pv_ps);

% ...（误差计算和可视化部分与原始代码相同）...
% 计算预测误差
pv_error = YTest_denorm - YPred_denorm;

% 计算相对误差 (仅考虑预测值大于0的情况)
valid_mask = YPred_denorm > 0;
pv_rel_error = zeros(size(pv_error));
pv_rel_error(valid_mask) = pv_error(valid_mask) ./ YPred_denorm(valid_mask);

% 移除异常值 (超过3个标准差)
pv_rel_error_flat = pv_rel_error(:);
std_threshold = 3 * std(pv_rel_error_flat);
valid_idx = abs(pv_rel_error_flat) < std_threshold;
pv_rel_error_clean = pv_rel_error_flat(valid_idx);

% 计算误差统计
pv_error_mean = mean(pv_rel_error_clean);
pv_error_std = std(pv_rel_error_clean);


% 可视化误差分布
figure('Position', [100, 100, 800, 500]);
histfit(pv_rel_error_clean, 30, 'normal');
title('光伏预测相对误差分布');
xlabel('相对误差');
ylabel('频率');
grid on;
legend('实际分布', '正态拟合');
text(0.05, 0.9, sprintf('均值: %.4f\n标准差: %.4f', pv_error_mean, pv_error_std), ...
'Units', 'normalized', 'FontSize', 10);

% 设置误差参数
params.pv_error_std = pv_error_std;
fprintf('MLP预测误差统计: 均值=%.4f, 标准差=%.4f\n', pv_error_mean, pv_error_std);

% 可视化部分预测结果
figure;
plot(YTest_denorm(1:96*7), 'b-', 'LineWidth', 1.5);
hold on;
plot(YPred_denorm(1:96*7), 'r--', 'LineWidth', 1.5);
title('光伏功率预测结果 (前200个测试点)');
xlabel('时间点');
ylabel('光伏功率');
legend('实际值', 'MLP预测');
grid on;





clear all

load('pv_72days.mat'); % 1440×55矩阵 (每分钟数据)

% 初始化15分钟间隔矩阵
pv_15min = zeros(72, 96); % 55天×96个15分钟间隔

% 处理光伏数据 - 转换为15分钟平均值
for day = 1:72
    % 将分钟数据转换为15分钟区块
    minute_data = pv_72days(:, day);
    reshaped_data = reshape(minute_data, 15, 96); % 15分钟×96区块
    pv_15min(day, :) = mean(reshaped_data, 1);   % 计算每15分钟平均值
end
%% GRU光伏预测模型 (提前一小时预测)
% 参数设置
lookback = 24*4;  % 使用过去24小时数据（96个15分钟点）
horizon = 4;      % 提前一小时预测（4个15分钟点）
numFeatures = 1;  % 单变量时间序列
numHiddenUnits = 100; % GRU隐藏单元数

% 准备数据（与LSTM相同）
pv_sequence = pv_15min'; 
pv_sequence = pv_sequence(:);
[pv_normalized, pv_ps] = mapminmax(pv_sequence', 0, 1);
pv_normalized = pv_normalized';

X = {};
Y = [];
for i = 1:(length(pv_normalized) - lookback - horizon + 1)
    X{end+1} = pv_normalized(i:i+lookback-1)';
    Y(end+1) = pv_normalized(i+lookback+horizon-1);
end

% 划分训练测试集
train_ratio = 0.8;
numTrain = floor(length(X) * train_ratio);
XTrain = X(1:numTrain);
YTrain = Y(1:numTrain);
XTest = X(numTrain+1:end);
YTest = Y(numTrain+1:end);

% 转换为MATLAB需要的格式
XTrain = XTrain';
YTrain = YTrain';
XTest = XTest';
YTest = YTest';

% GRU网络结构
layers = [ ...
    sequenceInputLayer(numFeatures)  % 输入[1×96]序列
    gruLayer(numHiddenUnits, 'OutputMode', 'last') % GRU层替换LSTM
    fullyConnectedLayer(50)
    reluLayer()
    fullyConnectedLayer(1)
    regressionLayer()];

% 训练选项（与LSTM相同）
options = trainingOptions('adam', ...
    'MaxEpochs', 30, ...
    'MiniBatchSize', 64, ...
    'InitialLearnRate', 0.001, ...
    'LearnRateSchedule','piecewise', ...
    'LearnRateDropFactor',0.7, ...
    'LearnRateDropPeriod',10, ...
    'Shuffle','every-epoch', ...
    'Verbose',1, ...
    'Plots','training-progress');

% 训练模型
fprintf('训练GRU模型...\n');
net = trainNetwork(XTrain, YTrain, layers, options);

% 预测及后续评估（与LSTM相同）
YPred = predict(net, XTest, 'MiniBatchSize',64);
YTest_denorm = mapminmax('reverse', YTest, pv_ps);
YPred_denorm = mapminmax('reverse', YPred, pv_ps);

% 计算预测误差
pv_error = YTest_denorm - YPred_denorm;

% 计算相对误差 (仅考虑预测值大于0的情况)
valid_mask = YPred_denorm > 0;
pv_rel_error = zeros(size(pv_error));
pv_rel_error(valid_mask) = pv_error(valid_mask) ./ YPred_denorm(valid_mask);

% 移除异常值 (超过3个标准差)
pv_rel_error_flat = pv_rel_error(:);
std_threshold = 3 * std(pv_rel_error_flat);
valid_idx = abs(pv_rel_error_flat) < std_threshold;
pv_rel_error_clean = pv_rel_error_flat(valid_idx);

% 计算误差统计
pv_error_mean = mean(pv_rel_error_clean);
pv_error_std = std(pv_rel_error_clean);


% 可视化误差分布
figure('Position', [100, 100, 800, 500]);
histfit(pv_rel_error_clean, 30, 'normal');
title('光伏预测相对误差分布');
xlabel('相对误差');
ylabel('频率');
grid on;
legend('实际分布', '正态拟合');
text(0.05, 0.9, sprintf('均值: %.4f\n标准差: %.4f', pv_error_mean, pv_error_std), ...
'Units', 'normalized', 'FontSize', 10);

% 设置误差参数
params.pv_error_std = pv_error_std;
fprintf('GRU预测误差统计: 均值=%.4f, 标准差=%.4f\n', pv_error_mean, pv_error_std);

% 可视化部分预测结果
figure;
plot(YTest_denorm(1:96*7), 'b-', 'LineWidth', 1.5);
hold on;
plot(YPred_denorm(1:96*7), 'r--', 'LineWidth', 1.5);
title('光伏功率预测结果 (前200个测试点)');
xlabel('时间点');
ylabel('光伏功率');
legend('实际值', 'GRU预测');
grid on;





clear all

load('pv_72days.mat'); % 1440×55矩阵 (每分钟数据)

% 初始化15分钟间隔矩阵
pv_15min = zeros(72, 96); % 55天×96个15分钟间隔

% 处理光伏数据 - 转换为15分钟平均值
for day = 1:72
    % 将分钟数据转换为15分钟区块
    minute_data = pv_72days(:, day);
    reshaped_data = reshape(minute_data, 15, 96); % 15分钟×96区块
    pv_15min(day, :) = mean(reshaped_data, 1);   % 计算每15分钟平均值
end
%% ARIMA光伏预测模型 (提前一小时预测)
% 参数设置
lookback = 24*4;  % 使用过去24小时数据（96个15分钟点）
horizon = 4;      % 提前一小时预测（4个15分钟点）

% 准备数据（与之前模型相同）
pv_sequence = pv_15min'; 
pv_sequence = pv_sequence(:);
[pv_normalized, pv_ps] = mapminmax(pv_sequence', 0, 1);
pv_normalized = pv_normalized';

% 创建输入和输出序列
X = {};
Y = [];
for i = 1:(length(pv_normalized) - lookback - horizon + 1)
    X{end+1} = pv_normalized(i:i+lookback-1)';
    Y(end+1) = pv_normalized(i+lookback+horizon-1);
end

% 划分训练集和测试集
train_ratio = 0.8;
numTrain = floor(length(X) * train_ratio);
numTest = length(X) - numTrain;

% 获取原始序列中测试集对应的位置
test_start_idx = numTrain + lookback + horizon;  % 测试集第一个目标点的原始位置
test_targets = pv_normalized(test_start_idx:test_start_idx+numTest-1);

% 使用训练集数据拟合ARIMA模型（使用原始序列的前面部分）
train_data = pv_normalized(1:numTrain+lookback+horizon-1);

% 自动确定ARIMA模型阶数 (需要Econometrics Toolbox)
try
    % 尝试使用自动ARIMA定阶
    fprintf('自动确定ARIMA模型阶数...\n');
    arima_model = autoarima(train_data);
    fprintf('自动选择的ARIMA模型: %s\n', tostring(arima_model));
catch
    % 如果自动定阶失败，使用手动指定的ARIMA(2,1,2)模型
    fprintf('自动定阶失败，使用默认ARIMA(2,1,2)模型\n');
    arima_model = arima(2,1,2); % (p,d,q)阶数
end

% 拟合ARIMA模型
fprintf('拟合ARIMA模型...\n');
est_model = estimate(arima_model, train_data);

% 进行滚动预测
Y_pred = zeros(numTest, 1);
history = train_data;  % 初始历史数据

for i = 1:numTest
    % 预测未来4个点，取第4个点作为预测值
    [y_future, ~] = forecast(est_model, horizon, history);
    Y_pred(i) = y_future(horizon);
    
    % 添加实际观测值到历史数据
    if i <= numTest
        next_obs = pv_normalized(numTrain+lookback+horizon-1 + i);
        history = [history; next_obs]; %#ok<AGROW>
    end
end

% 反归一化预测值和实际值
YTest_denorm = mapminmax('reverse', test_targets', pv_ps);
YPred_denorm = mapminmax('reverse', Y_pred', pv_ps);

% 计算预测误差
pv_error = YTest_denorm - YPred_denorm;

% 计算相对误差 (仅考虑预测值大于0的情况)
valid_mask = YPred_denorm > 0;
pv_rel_error = zeros(size(pv_error));
pv_rel_error(valid_mask) = pv_error(valid_mask) ./ YPred_denorm(valid_mask);

% 移除异常值 (超过3个标准差)
pv_rel_error_flat = pv_rel_error(:);
std_threshold = 3 * std(pv_rel_error_flat);
valid_idx = abs(pv_rel_error_flat) < std_threshold;
pv_rel_error_clean = pv_rel_error_flat(valid_idx);

% 计算误差统计
pv_error_mean = mean(pv_rel_error_clean);
pv_error_std = std(pv_rel_error_clean);

% 可视化误差分布
figure('Position', [100, 100, 800, 500]);
histfit(pv_rel_error_clean, 30, 'normal');
title('ARIMA光伏预测相对误差分布');
xlabel('相对误差');
ylabel('频率');
grid on;
legend('实际分布', '正态拟合');
text(0.05, 0.9, sprintf('均值: %.4f\n标准差: %.4f', pv_error_mean, pv_error_std), ...
'Units', 'normalized', 'FontSize', 10);

% 设置误差参数
params.pv_error_std = pv_error_std;
fprintf('ARIMA预测误差统计: 均值=%.4f, 标准差=%.4f\n', pv_error_mean, pv_error_std);

% 可视化部分预测结果
figure;
plot(YTest_denorm(1:min(96*7, numTest)), 'b-', 'LineWidth', 1.5);
hold on;
plot(YPred_denorm(1:min(96*7, numTest)), 'r--', 'LineWidth', 1.5);
title('光伏功率预测结果 (ARIMA模型)');
xlabel('时间点');
ylabel('光伏功率');
legend('实际值', 'ARIMA预测');
grid on;

