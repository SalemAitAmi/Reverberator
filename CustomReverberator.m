% Define the custom reverberator class
classdef CustomReverberator < audioPlugin
    properties
        inputGain = 0.5; % Gain for the input signal
        reverbGain = 0.5; % Gain for the reverb signal
        totalDelay = 0.15; % Total delay time in seconds for diffusion steps
        numDiffuseSteps = 3; % Number of diffusion steps
        numChannels = 4; % Number of channels (must be a power of 2)
    end

    methods
        function obj = CustomReverberator()
            % Constructor
            audioPlugin(obj);
            obj.PluginName = 'CustomReverberator';
            obj.MaxNumInputChannels = 2;
            obj.MaxNumOutputChannels = 2;
            obj.Latency = 0; % Set latency to 0 for real-time processing

            % Define the plugin interface using audioPluginInterface
            interface = audioPluginInterface(obj);
            interface.addProperty('inputGain', 'Numeric', 'Gain for the input signal', 'Min', 0, 'Max', 1);
            interface.addProperty('reverbGain', 'Numeric', 'Gain for the reverb signal', 'Min', 0, 'Max', 1);
            interface.addProperty('totalDelay', 'Numeric', 'Total delay time in seconds for diffusion steps', 'Min', 0.01, 'Max', 5);
            interface.addProperty('numDiffuseSteps', 'Numeric', 'Number of diffusion steps', 'Min', 1, 'Max', 10);
            interface.addProperty('numChannels', 'Numeric', 'Number of channels (must be a power of 2)', 'Min', 2, 'Max', 16, 'Validate', @isPowerOfTwo);
            obj.Interface = interface;
        end

        function y = process(obj, x)
            % Processing function
            numSamples = size(x, 2);

            % Duplicate the input to numChannels
            input = repmat(x, 1, obj.numChannels);

            % Diffuse the input using random in-range delays and flips
            diffusedInput = diffuseInput(obj, input);

            % Generate the wet signal using the FDN
            wetSignal = generateWetSignal(obj, diffusedInput);

            % Mix the wet and dry signals
            drySignal = obj.inputGain * x;
            wetSignal = obj.reverbGain * wetSignal;
            output = drySignal + wetSignal;

            % Downmix to stereo output
            y = output(:, 1:2);
        end

        function diffusedInput = diffuseInput(obj, input)
            numSamples = size(input, 2);
            delayTimes = getDelayTimes(obj);
            polarityFlips = rand(obj.numChannels, numSamples) < 0.5;

            diffusedInput = input;
            for step = 1:obj.numDiffuseSteps
                delays = delayTimes(:, step);
                diffusedInput = applyDelaysAndFlips(diffusedInput, delays, polarityFlips);
                diffusedInput = shuffleChannels(diffusedInput);
                diffusedInput = applyHadamardMatrix(diffusedInput);
            end
        end

        function delays = getDelayTimes(obj)
            % Generate random delay times for each diffusion step
            totalSamples = obj.SampleRate * obj.totalDelay;
            minDelay = ceil(totalSamples / (2 * obj.numDiffuseSteps));
            maxDelay = floor(totalSamples / obj.numDiffuseSteps);
            delays = zeros(obj.numChannels, obj.numDiffuseSteps);
            for step = 1:obj.numDiffuseSteps
                delays(:, step) = randi([minDelay, maxDelay], obj.numChannels, 1);
            end
        end

        function output = applyDelaysAndFlips(input, delays, flips)
            numSamples = size(input, 2);
            output = zeros(size(input));
            for chan = 1:size(input, 1)
                delay = delays(chan, 1);
                [~, indices] = rem(indices, numSamples) + delay;
                output(chan, indices) = input(chan, :) .* flips(chan, :);
            end
        end

        function output = shuffleChannels(input)
            % Shuffle the columns of the input matrix randomly
            numChannels = size(input, 1);
            permutation = randperm(numChannels);
            output = input(:, permutation);
        end

        function output = applyHadamardMatrix(input)
            % Apply the Hadamard matrix to each channel
            numChannels = size(input, 1);
            hadamardMatrix = hadamard(numChannels);
            output = input * hadamardMatrix;
        end

        function wetSignal = generateWetSignal(obj, diffusedInput)
            numSamples = size(diffusedInput, 2);
            feedbackDelays = cumsum(getDelayTimes(obj), 2) - 1;
            decayGain = 0.9;

            wetSignal = zeros(size(diffusedInput));
            householderMatrix = householder(obj.numChannels);
            for sample = 1:numSamples
                feedbackInput = wetSignal(:, max(1, sample - feedbackDelays(:, end)));
                processedInput = feedbackInput .* decayGain;
                processedInput = processedInput * householderMatrix;
                wetSignal(:, sample) = diffusedInput(:, sample) + processedInput;
            end

            % Normalize the wet signal
            wetSignal = wetSignal / max(abs(wetSignal));
        end
    end
end

% Helper function to generate a Householder matrix
function H = householder(n)
    v = randn(n, 1);
    v = v / norm(v);
    H = eye(n) - 2 * v * v';
end